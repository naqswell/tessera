//! Small Unix pipe boundary; no process launcher or access-module dependency.
use crate::Result;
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
        signal_hook::flag::register(signal, flag.clone()).map_err(|e| e.to_string())?;
    }
    Ok(())
}

pub fn check_cancelled() -> Result<()> {
    if CANCELLED.get().is_some_and(|f| f.load(Ordering::Relaxed)) {
        Err("Cancelled".into())
    } else {
        Ok(())
    }
}

struct Nonblocking(i32, i32);
impl Nonblocking {
    fn new(fd: i32) -> Result<Self> {
        let flags = unsafe { libc::fcntl(fd, libc::F_GETFL) };
        if flags < 0 || unsafe { libc::fcntl(fd, libc::F_SETFL, flags | libc::O_NONBLOCK) } < 0 {
            return Err(std::io::Error::last_os_error().to_string());
        }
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
        check_cancelled()?;
        if Instant::now() >= deadline {
            return Err("Pipe deadline exceeded".into());
        }
        let mut descriptor = libc::pollfd {
            fd,
            events,
            revents: 0,
        };
        let result = unsafe { libc::poll(&mut descriptor, 1, 50) };
        if result > 0 {
            return Ok(());
        }
        if result < 0 && std::io::Error::last_os_error().kind() != std::io::ErrorKind::Interrupted {
            return Err(std::io::Error::last_os_error().to_string());
        }
    }
}

pub fn read_request() -> Result<Vec<u8>> {
    let mut input = std::io::stdin().lock();
    let fd = input.as_raw_fd();
    let _guard = Nonblocking::new(fd)?;
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut output = Vec::new();
    loop {
        ready(fd, libc::POLLIN, deadline)?;
        let mut buffer = [0; 8192];
        match input.read(&mut buffer) {
            Ok(0) => return Ok(output),
            Ok(n) => {
                output.extend_from_slice(&buffer[..n]);
                if output.len() > 128 * 1024 {
                    return Err("Request exceeds 128 KiB".into());
                }
            }
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::Interrupted
                ) => {}
            Err(e) => return Err(e.to_string()),
        }
    }
}

pub fn write_response(bytes: &[u8]) -> Result<()> {
    // Write the descriptor directly: a buffered stdout destructor could block.
    let duplicate = unsafe { libc::dup(libc::STDOUT_FILENO) };
    if duplicate < 0 {
        return Err(std::io::Error::last_os_error().to_string());
    }
    let mut output = unsafe { std::fs::File::from_raw_fd(duplicate) };
    let fd = output.as_raw_fd();
    let _guard = Nonblocking::new(fd)?;
    let deadline = Instant::now() + Duration::from_secs(5);
    let mut remaining = bytes;
    while !remaining.is_empty() {
        ready(fd, libc::POLLOUT, deadline)?;
        match output.write(remaining) {
            Ok(0) => return Err("Output made no progress".into()),
            Ok(n) => remaining = &remaining[n..],
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::Interrupted
                ) => {}
            Err(e) => return Err(e.to_string()),
        }
    }
    Ok(())
}
