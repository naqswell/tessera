use crate::{Error, Result};
use std::{io, os::fd::RawFd, time::Instant};

pub(crate) fn read_stdin(deadline: Instant, cap: usize) -> Result<Vec<u8>> {
    let mut bytes = Vec::new();
    let mut buffer = [0; 8192];
    loop {
        crate::check_cancelled()?;
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            return Err(Error::new(
                "timeout",
                "Request input deadline exceeded; close stdin after JSON",
            ));
        }
        let mut fd = libc::pollfd {
            fd: libc::STDIN_FILENO,
            events: libc::POLLIN,
            revents: 0,
        };
        // SAFETY: poll receives one initialized pollfd. read writes only within
        // the provided buffer; this process has no competing stdin reader.
        let polled = unsafe { libc::poll(&mut fd, 1, remaining.as_millis().clamp(1, 100) as i32) };
        if polled < 0 {
            if io::Error::last_os_error().kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(Error::new("input", "Cannot poll stdin"));
        }
        if polled == 0 {
            continue;
        }
        let n = unsafe { libc::read(libc::STDIN_FILENO, buffer.as_mut_ptr().cast(), buffer.len()) };
        if n < 0 {
            if matches!(
                io::Error::last_os_error().kind(),
                io::ErrorKind::Interrupted | io::ErrorKind::WouldBlock
            ) {
                continue;
            }
            return Err(Error::new("input", "Cannot read stdin"));
        }
        if n == 0 {
            return Ok(bytes);
        }
        if bytes.len() + n as usize > cap {
            return Err(Error::new("input_limit", "Request exceeds 64 KiB"));
        }
        bytes.extend_from_slice(&buffer[..n as usize]);
    }
}

struct OutputFlags {
    fd: RawFd,
    original: i32,
}

impl Drop for OutputFlags {
    fn drop(&mut self) {
        // SAFETY: the caller retains the descriptor throughout this function.
        // Restore flags because inherited stdout may share an open description.
        unsafe {
            libc::fcntl(self.fd, libc::F_SETFL, self.original);
        }
    }
}

pub(crate) fn write_output(fd: RawFd, bytes: &[u8], deadline: Instant) -> Result<()> {
    // SAFETY: fd is retained by the caller; fcntl takes these scalar arguments.
    let original = unsafe { libc::fcntl(fd, libc::F_GETFL) };
    if original < 0 || unsafe { libc::fcntl(fd, libc::F_SETFL, original | libc::O_NONBLOCK) } < 0 {
        return Err(Error::new("output", "Cannot configure response output"));
    }
    let _flags = OutputFlags { fd, original };
    let mut written = 0;
    let mut attempted = false;
    while written < bytes.len() {
        // A cancellation error may itself be delivered by one immediate
        // nonblocking write. Never wait or keep writing after cancellation.
        if attempted {
            crate::check_cancelled()?;
        }
        if Instant::now() >= deadline {
            return Err(Error::new("timeout", "Response output deadline exceeded"));
        }
        attempted = true;
        let end = (written + 8192).min(bytes.len());
        // SAFETY: this slice remains live for the duration of write.
        let count = unsafe { libc::write(fd, bytes[written..end].as_ptr().cast(), end - written) };
        if count > 0 {
            written += count as usize;
            continue;
        }
        if count == 0 {
            return Err(Error::new("output", "Response output made no progress"));
        }
        let error = io::Error::last_os_error();
        if error.kind() == io::ErrorKind::Interrupted {
            continue;
        }
        if error.kind() != io::ErrorKind::WouldBlock {
            return Err(Error::new("output", "Cannot write response"));
        }
        crate::check_cancelled()?;
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            return Err(Error::new("timeout", "Response output deadline exceeded"));
        }
        let mut pollfd = libc::pollfd {
            fd,
            events: libc::POLLOUT,
            revents: 0,
        };
        // SAFETY: one initialized pollfd; bounded polling also observes signals.
        let polled =
            unsafe { libc::poll(&mut pollfd, 1, remaining.as_millis().clamp(1, 100) as i32) };
        if polled < 0 && io::Error::last_os_error().kind() != io::ErrorKind::Interrupted {
            return Err(Error::new("output", "Cannot poll response output"));
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::fd::AsRawFd;
    use std::time::Duration;

    #[test]
    fn unread_output_has_a_deadline_and_restores_descriptor_flags() {
        let (writer, _unread_peer) = std::os::unix::net::UnixStream::pair().unwrap();
        let fd = writer.as_raw_fd();
        // SAFETY: writer retains this descriptor for the entire test.
        let original = unsafe { libc::fcntl(fd, libc::F_GETFL) };
        let start = Instant::now();
        let result = write_output(
            fd,
            &vec![b'x'; 2 * 1024 * 1024],
            start + Duration::from_millis(100),
        );
        assert_eq!(result.unwrap_err().kind, "timeout");
        assert!(start.elapsed() < Duration::from_secs(2));
        // SAFETY: descriptor remains owned and open.
        let restored = unsafe { libc::fcntl(fd, libc::F_GETFL) };
        assert!(restored >= 0);
        assert_eq!(restored & libc::O_NONBLOCK, original & libc::O_NONBLOCK);
    }
}
