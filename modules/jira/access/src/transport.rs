use reqwest::{
    Url,
    blocking::Client,
    header::{AUTHORIZATION, HeaderValue},
};
use std::{
    io::Read,
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};
use tessera_jira_core::{Error, Result, Transport, check_cancelled};

pub(crate) struct Https {
    base: String,
    token: HeaderValue,
    client: Client,
}

impl Https {
    pub(crate) fn from_env() -> Result<Self> {
        let env = |name| {
            std::env::var(name).map_err(|_| config("Missing or non-UTF-8 Jira configuration"))
        };
        let profile = env("TESSERA_JIRA_PROFILE")?;
        if profile != "server-dc-v2" {
            return Err(Error::new(
                "unsupported_profile",
                "Only explicit server-dc-v2 is supported",
            ));
        }
        let base = validate_base(&env("TESSERA_JIRA_URL")?)?;
        let secret = env("TESSERA_JIRA_TOKEN")?;
        if secret.is_empty() || secret.len() > 8192 || !secret.bytes().all(|b| b.is_ascii_graphic())
        {
            return Err(config(
                "TESSERA_JIRA_TOKEN must be a nonempty bounded PAT without whitespace",
            ));
        }
        let mut token = HeaderValue::from_str(&format!("Bearer {secret}"))
            .map_err(|_| config("Invalid Jira PAT"))?;
        token.set_sensitive(true);
        let client = client_builder()
            .https_only(true)
            .build()
            .map_err(|_| config("Cannot initialize HTTPS client"))?;
        Ok(Self {
            base,
            token,
            client,
        })
    }
}

fn client_builder() -> reqwest::blocking::ClientBuilder {
    Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .no_proxy()
        .retry(reqwest::retry::never())
        .connect_timeout(Duration::from_secs(10))
        .timeout(Duration::from_secs(70))
}

fn config(message: &str) -> Error {
    Error::new("configuration", message)
}

fn validate_base(raw: &str) -> Result<String> {
    let invalid = || {
        config(
            "TESSERA_JIRA_URL must be an HTTPS origin with an optional simple context path; no credentials, query or fragment",
        )
    };
    // Reject URL parser normalization and escaped path separators. A simple
    // ASCII context path is sufficient for this initial explicit profile.
    if raw.trim() != raw || raw.contains('\\') || raw.chars().any(char::is_control) {
        return Err(invalid());
    }
    let url = Url::parse(raw).map_err(|_| invalid())?;
    if url.scheme() != "https"
        || url.host_str().is_none()
        || !url.username().is_empty()
        || url.password().is_some()
        || url.query().is_some()
        || url.fragment().is_some()
        || raw
            .split("://")
            .nth(1)
            .is_some_and(|s| s.split('/').next().unwrap_or("").contains('@'))
    {
        return Err(invalid());
    }
    let authority_and_path = raw.split_once("://").ok_or_else(invalid)?.1;
    if authority_and_path.starts_with('/') {
        return Err(invalid());
    }
    let path = authority_and_path
        .split_once('/')
        .map_or("", |(_, path)| path);
    if !path
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b"/_-".contains(&b))
        || path.contains("//")
    {
        return Err(invalid());
    }
    Ok(url.as_str().trim_end_matches('/').to_owned())
}

fn http_error(error: reqwest::Error) -> Error {
    // Never expose reqwest diagnostics: they may contain the endpoint or JQL.
    if error.is_timeout() {
        Error::new("timeout", "HTTPS request deadline exceeded")
    } else {
        Error::new("transport", "HTTPS request failed")
    }
}

impl Transport for Https {
    fn adapter(&self) -> &'static str {
        "https"
    }
    fn profile(&self) -> &'static str {
        "server-dc-v2"
    }

    fn get(&self, path: &str, deadline: Instant, cap: usize) -> Result<Vec<u8>> {
        check_cancelled()?;
        // Core paths only: never follow metadata URLs or accept another origin.
        if !path.starts_with("/rest/api/2/") || path.contains('#') || path.contains('\\') {
            return Err(config("Unsupported Jira REST path"));
        }
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            return Err(Error::new("timeout", "HTTPS request deadline exceeded"));
        }
        let client = self.client.clone();
        let url = format!("{}{path}", self.base);
        let token = self.token.clone();
        let (tx, rx) = mpsc::sync_channel(1);
        // This adapter is an executable, not a background runtime. Blocking
        // reqwest runs on one bounded worker so the CLI can observe signals
        // while DNS, TLS or a body read blocks. Process exit terminates that
        // worker on cancellation; no child processes are created.
        thread::Builder::new()
            .name("jira-https".into())
            .spawn(move || {
                let result = (|| {
                    let response = client
                        .get(url)
                        .header(AUTHORIZATION, token)
                        .header(reqwest::header::ACCEPT, "application/json")
                        .timeout(remaining)
                        .send()
                        .map_err(http_error)?;
                    let status = response.status();
                    if !status.is_success() {
                        return Err(Error::new(
                            "http",
                            format!("Jira returned HTTP {}", status.as_u16()),
                        ));
                    }
                    if !response
                        .headers()
                        .get(reqwest::header::CONTENT_TYPE)
                        .and_then(|h| h.to_str().ok())
                        .and_then(|h| h.split(';').next())
                        .is_some_and(|h| h.trim().eq_ignore_ascii_case("application/json"))
                    {
                        return Err(Error::new(
                            "invalid_response",
                            "Expected application/json from Jira",
                        ));
                    }
                    if response.content_length().is_some_and(|n| n > cap as u64) {
                        return Err(Error::new(
                            "output_limit",
                            "Jira body exceeded its byte limit",
                        ));
                    }
                    let mut bytes = Vec::new();
                    response
                        .take(cap as u64 + 1)
                        .read_to_end(&mut bytes)
                        .map_err(|error| {
                            if error.kind() == std::io::ErrorKind::TimedOut
                                || Instant::now() >= deadline
                            {
                                Error::new("timeout", "HTTPS response body deadline exceeded")
                            } else {
                                Error::new("transport", "Cannot read HTTPS response body")
                            }
                        })?;
                    if bytes.len() > cap {
                        return Err(Error::new(
                            "output_limit",
                            "Jira body exceeded its byte limit",
                        ));
                    }
                    Ok(bytes)
                })();
                let _ = tx.send(result);
            })
            .map_err(|_| Error::new("process", "Cannot start HTTPS worker"))?;
        loop {
            check_cancelled()?;
            let remaining = deadline.saturating_duration_since(Instant::now());
            if remaining.is_zero() {
                return Err(Error::new("timeout", "HTTPS request deadline exceeded"));
            }
            match rx.recv_timeout(remaining.min(Duration::from_millis(20))) {
                Ok(result) => return result,
                Err(mpsc::RecvTimeoutError::Timeout) => {}
                Err(mpsc::RecvTimeoutError::Disconnected) => {
                    return Err(Error::new("transport", "HTTPS worker stopped"));
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        io::{BufRead, BufReader, Write},
        net::TcpListener,
    };

    #[test]
    fn cancellation_child() {
        let Ok(base) = std::env::var("TESSERA_JIRA_TEST_CHILD_URL") else {
            return;
        };
        tessera_jira_core::install_signal_handlers().unwrap();
        let http = Https {
            base,
            token: HeaderValue::from_static("Bearer synthetic-test"),
            client: client_builder().build().unwrap(),
        };
        let error = http
            .get(
                "/rest/api/2/search",
                Instant::now() + Duration::from_secs(30),
                100,
            )
            .unwrap_err();
        println!("child-error: {}", error.kind);
        std::process::exit(1);
    }

    #[test]
    fn cancellation_exits_while_headers_block_and_closes_connection() {
        use std::process::{Command, Stdio};
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://{}", listener.local_addr().unwrap());
        let (ready_tx, ready_rx) = mpsc::sync_channel(1);
        let server = thread::spawn(move || {
            let (stream, _) = listener.accept().unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(5)))
                .unwrap();
            let mut reader = BufReader::new(stream);
            loop {
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                if line == "\r\n" {
                    break;
                }
            }
            ready_tx.send(()).unwrap();
            let mut byte = [0];
            assert_eq!(
                reader.read(&mut byte).unwrap(),
                0,
                "cancelled CLI must close its socket"
            );
        });
        let mut child = Command::new(std::env::current_exe().unwrap())
            .args([
                "--exact",
                "transport::tests::cancellation_child",
                "--nocapture",
            ])
            .env("TESSERA_JIRA_TEST_CHILD_URL", base)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        if ready_rx.recv_timeout(Duration::from_secs(5)).is_err() {
            let _ = child.kill();
            let _ = child.wait();
            panic!("Test HTTP request did not start");
        }
        // SAFETY: signal only the still-owned and unreaped test subprocess.
        assert_eq!(unsafe { libc::kill(child.id() as i32, libc::SIGTERM) }, 0);
        let deadline = Instant::now() + Duration::from_secs(3);
        while child.try_wait().unwrap().is_none() {
            if Instant::now() >= deadline {
                let _ = child.kill();
                let _ = child.wait();
                panic!("Cancellation remained blocked in HTTP");
            }
            thread::sleep(Duration::from_millis(10));
        }
        let output = child.wait_with_output().unwrap();
        assert!(!output.status.success());
        assert!(String::from_utf8_lossy(&output.stdout).contains("child-error: cancelled"));
        server.join().unwrap();
    }

    #[test]
    fn stalled_body_has_a_total_deadline() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://{}", listener.local_addr().unwrap());
        let server = thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut reader = BufReader::new(stream.try_clone().unwrap());
            loop {
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                if line == "\r\n" {
                    break;
                }
            }
            stream.write_all(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 10\r\n\r\n{").unwrap();
            thread::sleep(Duration::from_millis(300));
        });
        let http = Https {
            base,
            token: HeaderValue::from_static("Bearer test"),
            client: client_builder().build().unwrap(),
        };
        let start = Instant::now();
        assert_eq!(
            http.get(
                "/rest/api/2/search",
                start + Duration::from_millis(150),
                100
            )
            .unwrap_err()
            .kind,
            "timeout"
        );
        assert!(start.elapsed() < Duration::from_secs(2));
        server.join().unwrap();
    }

    #[test]
    fn endpoint_validation_rejects_ambiguous_or_insecure_configuration() {
        for base in [
            "http://example.test",
            "https://user@example.test",
            "https://@example.test",
            "https://example.test/?token=x",
            "https://example.test/#x",
            "https://example.test/a/../b",
            "https://example.test/%2fother",
            "https://example.test\\other",
            " https://example.test",
            "https://example.test/a//b",
            "https://example.test/\n",
            "https:///localhost",
        ] {
            assert!(validate_base(base).is_err(), "{base}");
        }
        assert_eq!(
            validate_base("https://example.test/jira/").unwrap(),
            "https://example.test/jira"
        );
    }

    fn fake(response: String) -> (Https, thread::JoinHandle<String>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let base = format!("http://{}/jira", listener.local_addr().unwrap());
        let handle = thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(3)))
                .unwrap();
            let mut reader = BufReader::new(stream.try_clone().unwrap());
            let mut request = String::new();
            loop {
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                request.push_str(&line);
                if line == "\r\n" {
                    break;
                }
            }
            stream.write_all(response.as_bytes()).unwrap();
            request
        });
        // HTTP is injected only inside this test module; there is no runtime
        // flag to relax production HTTPS or certificate validation.
        (
            Https {
                base,
                token: HeaderValue::from_static("Bearer synthetic-test"),
                client: client_builder().build().unwrap(),
            },
            handle,
        )
    }

    #[test]
    fn get_preserves_context_path_and_pat_and_does_not_follow_redirects() {
        let (http, server) = fake(
            "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\n\r\n{}"
                .into(),
        );
        assert_eq!(
            http.get(
                "/rest/api/2/search?jql=a%26b",
                Instant::now() + Duration::from_secs(3),
                100
            )
            .unwrap(),
            b"{}"
        );
        let request = server.join().unwrap().to_lowercase();
        assert!(request.starts_with("get /jira/rest/api/2/search?jql=a%26b http/1.1"));
        assert!(request.contains("authorization: bearer synthetic-test\r\n"));
        let (http, server) = fake(
            "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:1/never\r\nContent-Length: 0\r\n\r\n"
                .into(),
        );
        assert_eq!(
            http.get(
                "/rest/api/2/search",
                Instant::now() + Duration::from_secs(3),
                100
            )
            .unwrap_err()
            .kind,
            "http"
        );
        server.join().unwrap();
    }

    #[test]
    fn response_status_type_and_streaming_bounds_are_enforced() {
        for (response, kind) in [
            ("HTTP/1.1 429 Error\r\nContent-Length: 0\r\n\r\n", "http"),
            (
                "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 2\r\n\r\n{}",
                "invalid_response",
            ),
            (
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 1000\r\n\r\n",
                "output_limit",
            ),
            (
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n01234567890",
                "output_limit",
            ),
        ] {
            let (http, server) = fake(response.into());
            assert_eq!(
                http.get(
                    "/rest/api/2/search",
                    Instant::now() + Duration::from_secs(3),
                    10
                )
                .unwrap_err()
                .kind,
                kind
            );
            server.join().unwrap();
        }
    }
}
