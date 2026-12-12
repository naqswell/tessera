use std::{
    ffi::OsStr,
    io::{self, Read},
    os::{
        fd::{AsRawFd, RawFd},
        unix::process::CommandExt,
    },
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
};
use tessera_jira_core::{Error, Result, check_cancelled};

// One private process group per invocation. On every return, kill local
// descendants and reap the direct child. No reader threads can outlive it.
struct Process {
    child: Child,
    reaped: bool,
}
impl Process {
    fn finish(&mut self) -> io::Result<std::process::ExitStatus> {
        // SAFETY: The private group's leader has not been reaped, so its PID
        // cannot have been reused. Kill the group before releasing that PID.
        unsafe {
            libc::kill(-(self.child.id() as i32), libc::SIGKILL);
        }
        let result = self.child.wait();
        if result.is_ok() {
            self.reaped = true;
        }
        result
    }

    fn exited(&self) -> io::Result<bool> {
        // SAFETY: waitid initializes siginfo for our direct child. WNOWAIT
        // observes exit without reaping, keeping process-group identity pinned.
        let mut info: libc::siginfo_t = unsafe { std::mem::zeroed() };
        let result = unsafe {
            libc::waitid(
                libc::P_PID,
                self.child.id(),
                &mut info,
                libc::WEXITED | libc::WNOHANG | libc::WNOWAIT,
            )
        };
        if result < 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(info.si_signo != 0)
    }
}
impl Drop for Process {
    fn drop(&mut self) {
        if !self.reaped {
            let _ = self.finish();
        }
    }
}

fn nonblocking(fd: RawFd) -> Result<()> {
    // SAFETY: fd is a live owned pipe; F_GETFL and F_SETFL take these arguments.
    let flags = unsafe { libc::fcntl(fd, libc::F_GETFL) };
    if flags < 0 || unsafe { libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK) } < 0 {
        return Err(Error::new("process", "Cannot configure command pipes"));
    }
    Ok(())
}

fn drain(reader: &mut impl Read, bytes: &mut Vec<u8>, cap: usize) -> Result<bool> {
    let mut buffer = [0; 8192];
    // Yield even when a producer continuously fills the pipe.
    for _ in 0..32 {
        match reader.read(&mut buffer) {
            Ok(0) => return Ok(true),
            Ok(n) => {
                if bytes.len() + n > cap {
                    return Err(Error::new(
                        "output_limit",
                        "Command output exceeded its byte limit",
                    ));
                }
                bytes.extend_from_slice(&buffer[..n]);
            }
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => return Ok(false),
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(_) => return Err(Error::new("process", "Cannot read command output")),
        }
    }
    Ok(false)
}

pub(crate) fn run(command: &OsStr, path: &str, deadline: Instant, cap: usize) -> Result<Vec<u8>> {
    check_cancelled()?;
    if Instant::now() >= deadline {
        return Err(Error::new("timeout", "Command deadline exceeded"));
    }
    let child = Command::new(command)
        .args(["jira-api", "GET", path])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .process_group(0)
        .spawn()
        .map_err(|_| Error::new("process", "Cannot start configured mskmac executable"))?;
    let mut process = Process {
        child,
        reaped: false,
    };
    let mut stdout = process.child.stdout.take().expect("piped stdout");
    let mut stderr = process.child.stderr.take().expect("piped stderr");
    nonblocking(stdout.as_raw_fd())?;
    nonblocking(stderr.as_raw_fd())?;
    let (mut out, mut err) = (Vec::new(), Vec::new());
    let (mut out_done, mut err_done) = (false, false);
    loop {
        check_cancelled()?;
        if Instant::now() >= deadline {
            return Err(Error::new("timeout", "Command deadline exceeded"));
        }
        if !out_done {
            out_done = drain(&mut stdout, &mut out, cap)?;
        }
        if !err_done {
            err_done = drain(&mut stderr, &mut err, 64 * 1024)?;
        }
        // Wait only after EOF: this avoids reaping while descendants retain pipes.
        if out_done
            && err_done
            && process
                .exited()
                .map_err(|_| Error::new("process", "Cannot observe command exit"))?
        {
            let status = process
                .finish()
                .map_err(|_| Error::new("process", "Cannot reap command"))?;
            return interpret(out, &err, status.code());
        }
        thread::sleep(Duration::from_millis(5));
    }
}

fn interpret(out: Vec<u8>, err: &[u8], exit: Option<i32>) -> Result<Vec<u8>> {
    let text = std::str::from_utf8(err)
        .map_err(|_| Error::new("process", "Command diagnostics are not UTF-8"))?;
    let mut status = None;
    for line in text.lines().filter(|line| line.starts_with("HTTP ")) {
        let rest = &line[5..];
        let (code, content_type) = rest
            .split_once(' ')
            .ok_or_else(|| Error::new("transport_protocol", "Malformed helper HTTP status line"))?;
        let parsed = code.parse::<u16>().ok().filter(|c| (100..=599).contains(c));
        if code.len() != 3 || parsed.is_none() || status.is_some() {
            return Err(Error::new(
                "transport_protocol",
                "Malformed or ambiguous helper HTTP status",
            ));
        }
        status = Some((parsed.expect("checked"), content_type));
    }
    // Only exit 22 + an error status is the helper's HTTP-failure contract.
    if let Some((code, _)) = status
        && exit == Some(22)
        && code >= 400
    {
        return Err(Error::new("http", format!("Jira returned HTTP {code}")));
    }
    if exit != Some(0) {
        return Err(Error::new(
            "process",
            format!(
                "Command failed (exit {})",
                exit.map_or_else(|| "signal".into(), |n| n.to_string())
            ),
        ));
    }
    let (code, content_type) =
        status.ok_or_else(|| Error::new("transport_protocol", "Missing helper HTTP status"))?;
    if !(200..300).contains(&code) {
        return Err(Error::new(
            "transport_protocol",
            "Helper exit code contradicts HTTP status",
        ));
    }
    if !content_type
        .split(';')
        .next()
        .is_some_and(|s| s.trim().eq_ignore_ascii_case("application/json"))
    {
        return Err(Error::new(
            "invalid_response",
            "Expected application/json from Jira",
        ));
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, os::unix::fs::PermissionsExt};

    fn fake(body: &str) -> (tempfile::TempDir, std::path::PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fake-command");
        fs::write(&path, format!("#!/bin/sh\n{body}\n")).unwrap();
        fs::set_permissions(&path, fs::Permissions::from_mode(0o700)).unwrap();
        (dir, path)
    }

    #[test]
    fn helper_status_and_process_failure_are_distinct() {
        assert_eq!(
            interpret(
                b"{}".to_vec(),
                b"SSH diagnostic\nHTTP 200 application/json; charset=utf-8\n",
                Some(0)
            )
            .unwrap(),
            b"{}"
        );
        assert_eq!(
            interpret(vec![], b"HTTP 403 application/json\n", Some(22))
                .unwrap_err()
                .kind,
            "http"
        );
        assert_eq!(
            interpret(vec![], b"HTTP 403 application/json\n", Some(255))
                .unwrap_err()
                .kind,
            "process"
        );
        assert_eq!(
            interpret(vec![], b"network failure\n", Some(22))
                .unwrap_err()
                .kind,
            "process"
        );
        for stderr in [
            "HTTP 200 application/json\nHTTP 200 application/json\n",
            "HTTP 20 application/json\n",
            "HTTP nope application/json\n",
            "",
            "HTTP 403 application/json\n",
        ] {
            assert_eq!(
                interpret(vec![], stderr.as_bytes(), Some(0))
                    .unwrap_err()
                    .kind,
                "transport_protocol"
            );
        }
        assert_eq!(
            interpret(vec![], b"HTTP 200 text/html\n", Some(0))
                .unwrap_err()
                .kind,
            "invalid_response"
        );
    }

    #[test]
    fn fake_success_and_failure_are_reaped() {
        let (dir, command) = fake(
            "printf '%s' \"$$\" > \"$0.pid\"\nprintf '{}'\nprintf 'HTTP 200 application/json\\n' >&2",
        );
        let out = run(
            command.as_os_str(),
            "/rest/api/2/issue/DEMO-1",
            Instant::now() + Duration::from_secs(2),
            100,
        )
        .unwrap();
        assert_eq!(out, b"{}");
        let pid: i32 = fs::read_to_string(dir.path().join("fake-command.pid"))
            .unwrap()
            .parse()
            .unwrap();
        let mut status = 0;
        // SAFETY: only observes the recorded direct child; never signals a PID.
        assert_eq!(
            unsafe { libc::waitpid(pid, &mut status, libc::WNOHANG) },
            -1
        );
        assert_eq!(
            io::Error::last_os_error().raw_os_error(),
            Some(libc::ECHILD)
        );
    }

    #[test]
    fn deadline_cleans_descendants_even_after_leader_exits() {
        let (dir, command) = fake(
            "printf started > \"$0.started\"\n(sleep 1.3; printf leaked > \"$0.leak\") &\nexit 0",
        );
        let started = Instant::now();
        assert_eq!(
            run(
                command.as_os_str(),
                "/rest/api/2/search",
                started + Duration::from_secs(1),
                100
            )
            .unwrap_err()
            .kind,
            "timeout"
        );
        assert!(started.elapsed() < Duration::from_secs(2));
        assert!(dir.path().join("fake-command.started").exists());
        thread::sleep(Duration::from_millis(500));
        assert!(!dir.path().join("fake-command.leak").exists());
    }

    #[test]
    fn deadline_kills_running_child_and_reaps_it() {
        let (dir, command) = fake("printf '%s' \"$$\" > \"$0.pid\"\nsleep 30");
        assert_eq!(
            run(
                command.as_os_str(),
                "/rest/api/2/search",
                Instant::now() + Duration::from_secs(1),
                100
            )
            .unwrap_err()
            .kind,
            "timeout"
        );
        let pid: i32 = fs::read_to_string(dir.path().join("fake-command.pid"))
            .unwrap()
            .parse()
            .unwrap();
        let mut status = 0;
        // SAFETY: observes only the child PID recorded by this test.
        assert_eq!(
            unsafe { libc::waitpid(pid, &mut status, libc::WNOHANG) },
            -1
        );
        assert_eq!(
            io::Error::last_os_error().raw_os_error(),
            Some(libc::ECHILD)
        );
    }

    #[test]
    fn both_pipes_are_drained_and_bounded() {
        for body in [
            "while :; do printf '01234567890123456789'; done",
            "while :; do printf '01234567890123456789' >&2; done",
        ] {
            let (_dir, command) = fake(body);
            assert_eq!(
                run(
                    command.as_os_str(),
                    "/rest/api/2/search",
                    Instant::now() + Duration::from_secs(3),
                    100
                )
                .unwrap_err()
                .kind,
                "output_limit"
            );
        }
    }
}
