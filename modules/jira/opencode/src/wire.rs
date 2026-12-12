use crate::{Error, Result, check};
use std::{
    io::{Read, Write},
    os::fd::{AsRawFd, FromRawFd},
    sync::{
        Arc, OnceLock,
        atomic::{AtomicBool, Ordering},
    },
    time::{Duration, Instant},
};

static CANCELLED: OnceLock<Arc<AtomicBool>> = OnceLock::new();
pub fn install_signals() -> Result<()> {
    let flag = CANCELLED.get_or_init(|| Arc::new(AtomicBool::new(false)));
    for signal in [signal_hook::consts::SIGINT, signal_hook::consts::SIGTERM] {
        signal_hook::flag::register(signal, flag.clone())
            .map_err(|_| Error::invalid("Cannot install signal handler"))?;
    }
    Ok(())
}
pub fn cancelled() -> Result<()> {
    check(
        !CANCELLED.get().is_some_and(|f| f.load(Ordering::Relaxed)),
        "blocked",
        "Cancelled",
    )
}
pub struct Nonblocking(i32, i32);
impl Nonblocking {
    pub fn new(fd: i32) -> Result<Self> {
        let flags = unsafe { libc::fcntl(fd, libc::F_GETFL) };
        check(
            flags >= 0 && unsafe { libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK) } >= 0,
            "invalid_input",
            "Cannot configure bounded pipe",
        )?;
        Ok(Self(fd, flags))
    }
}
impl Drop for Nonblocking {
    fn drop(&mut self) {
        unsafe {
            libc::fcntl(self.0, libc::F_SETFL, self.1);
        }
    }
}
fn ready(fd: i32, events: i16, deadline: Instant) -> Result<()> {
    loop {
        cancelled()?;
        check(
            Instant::now() < deadline,
            "blocked",
            "Pipe deadline exceeded",
        )?;
        let mut p = libc::pollfd {
            fd,
            events,
            revents: 0,
        };
        let n = unsafe { libc::poll(&mut p, 1, 25) };
        if n > 0 {
            return Ok(());
        }
        if n < 0 && std::io::Error::last_os_error().kind() != std::io::ErrorKind::Interrupted {
            return Err(Error::invalid("Pipe polling failed"));
        }
    }
}
pub fn read_request() -> Result<Vec<u8>> {
    let mut input = std::io::stdin().lock();
    let fd = input.as_raw_fd();
    let _guard = Nonblocking::new(fd)?;
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut bytes = Vec::new();
    loop {
        ready(fd, libc::POLLIN, deadline)?;
        let mut buf = [0; 8192];
        match input.read(&mut buf) {
            Ok(0) => return Ok(bytes),
            Ok(n) => {
                bytes.extend_from_slice(&buf[..n]);
                check(
                    bytes.len() <= 128 * 1024,
                    "invalid_input",
                    "Request exceeds 128 KiB",
                )?;
            }
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::Interrupted
                ) => {}
            Err(_) => return Err(Error::invalid("Request read failed")),
        }
    }
}
pub fn write_response(bytes: &[u8]) -> Result<()> {
    let fd = unsafe { libc::dup(libc::STDOUT_FILENO) };
    check(fd >= 0, "blocked", "Output unavailable")?;
    let mut out = unsafe { std::fs::File::from_raw_fd(fd) };
    let _guard = Nonblocking::new(fd)?;
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut rest = bytes;
    while !rest.is_empty() {
        ready(fd, libc::POLLOUT, deadline)?;
        match out.write(rest) {
            Ok(0) => return Err(Error::invalid("Output made no progress")),
            Ok(n) => rest = &rest[n..],
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::Interrupted
                ) => {}
            Err(_) => return Err(Error::invalid("Output failed")),
        }
    }
    Ok(())
}
