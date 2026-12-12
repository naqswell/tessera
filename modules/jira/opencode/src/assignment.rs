use crate::{Error, Result, Target, check, files, wire};
use serde_json::Value;
use std::{
    fs,
    io::Read,
    os::{
        fd::AsRawFd,
        unix::{fs::PermissionsExt, process::CommandExt},
    },
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    time::{Duration, Instant},
};

pub fn resolve(command: &str) -> Result<PathBuf> {
    let p = Path::new(command);
    let candidates: Vec<PathBuf> = if p.is_absolute() {
        vec![p.into()]
    } else {
        check(
            p.components().count() == 1,
            "invalid_input",
            "Assignment command must be absolute or a PATH executable name",
        )?;
        std::env::split_paths(&std::env::var_os("PATH").unwrap_or_default())
            .filter(|p| p.is_absolute())
            .map(|p| p.join(command))
            .collect()
    };
    for p in candidates {
        if let Ok(m) = fs::metadata(&p)
            && m.is_file()
            && m.permissions().mode() & 0o111 != 0
        {
            return fs::canonicalize(p)
                .map_err(|_| Error::invalid("Assignment executable unavailable"));
        }
    }
    Err(Error::invalid("Assignment executable unavailable"))
}

struct Process(Child);
impl Drop for Process {
    fn drop(&mut self) {
        // The isolated process group also covers children retaining the output pipe.
        unsafe {
            libc::kill(-(self.0.id() as i32), libc::SIGKILL);
        }
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

pub fn observe(executable: &Path, destination: &Path) -> Result<Target> {
    check(
        executable.is_absolute()
            && fs::canonicalize(executable).ok().as_deref() == Some(executable),
        "blocked",
        "Frozen assignment executable changed",
    )?;
    let child = Command::new(executable)
        .args(["agent", "--json"])
        .current_dir(destination)
        .env_remove("TESSERA_JIRA_OPENCODE_PASSWORD")
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .process_group(0)
        .spawn()
        .map_err(|_| Error::blocked("Assignment command failed to start"))?;
    let mut process = Process(child);
    let mut output = process
        .0
        .stdout
        .take()
        .ok_or_else(|| Error::blocked("Assignment output unavailable"))?;
    let _guard = wire::Nonblocking::new(output.as_raw_fd())?;
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut bytes = Vec::new();
    let mut eof = false;
    loop {
        wire::cancelled()?;
        check(
            Instant::now() < deadline,
            "blocked",
            "Assignment command deadline exceeded",
        )?;
        let mut buf = [0; 8192];
        if !eof {
            match output.read(&mut buf) {
                Ok(0) => eof = true,
                Ok(n) => {
                    bytes.extend_from_slice(&buf[..n]);
                    check(
                        bytes.len() <= 1024 * 1024,
                        "blocked",
                        "Assignment output exceeds 1 MiB",
                    )?;
                }
                Err(e)
                    if matches!(
                        e.kind(),
                        std::io::ErrorKind::WouldBlock | std::io::ErrorKind::Interrupted
                    ) => {}
                Err(_) => return Err(Error::blocked("Assignment output failed")),
            }
        }
        if eof
            && let Some(status) = process
                .0
                .try_wait()
                .map_err(|_| Error::blocked("Assignment wait failed"))?
        {
            check(
                status.success(),
                "blocked",
                "Assignment command failed; native Inbox availability is required",
            )?;
            break;
        }
        std::thread::sleep(Duration::from_millis(5));
    }
    let v: Value = serde_json::from_slice(&bytes)
        .map_err(|_| Error::blocked("Invalid assignment response"))?;
    for p in [&v["worktree"], &v["current"]["worktree"]] {
        let path = p
            .as_str()
            .ok_or_else(|| Error::blocked("Missing current worktree binding"))?;
        check(
            files::canonical(Path::new(path))? == destination && Path::new(path) == destination,
            "blocked",
            "Assignment worktree mismatch",
        )?;
    }
    let target: Target = serde_json::from_value(v["current"]["to"].clone())
        .map_err(|_| Error::blocked("Missing exact current recipient"))?;
    target.validate()?;
    Ok(target)
}
