//! Private state policy shared in spirit with handoff, without a crate dependency.
use crate::{Error, Result, check};
use std::{
    fs::{self, DirBuilder, File, OpenOptions},
    io::{Read, Write},
    os::{
        fd::AsRawFd,
        unix::fs::{DirBuilderExt, MetadataExt, OpenOptionsExt, PermissionsExt},
    },
    path::{Component, Path, PathBuf},
};

pub const LIMIT: u64 = 128 * 1024 * 1024;

pub fn absolute(path: &Path) -> Result<()> {
    check(
        path.is_absolute()
            && path
                .components()
                .all(|c| matches!(c, Component::RootDir | Component::Normal(_))),
        "invalid_input",
        "Expected an absolute path without parent components",
    )
}

pub fn canonical(path: &Path) -> Result<PathBuf> {
    absolute(path)?;
    let result = fs::canonicalize(path).map_err(|_| Error::invalid("Directory unavailable"))?;
    check(
        result.is_dir(),
        "invalid_input",
        "Expected an existing directory",
    )?;
    Ok(result)
}

fn trusted(path: &Path, private: bool) -> Result<()> {
    let m = fs::symlink_metadata(path).map_err(|_| Error::invalid("Directory unavailable"))?;
    let uid = unsafe { libc::geteuid() };
    check(
        m.is_dir()
            && (m.uid() == uid || m.uid() == 0)
            && (m.mode() & 0o022 == 0 || (m.uid() == 0 && m.mode() & 0o1000 != 0))
            && (!private || (m.uid() == uid && m.mode() & 0o777 == 0o700)),
        "invalid_input",
        "Unsafe directory ownership, permissions or symlink",
    )
}

pub fn private_parent(path: &Path) -> Result<()> {
    absolute(path)?;
    let parent = path
        .parent()
        .ok_or_else(|| Error::invalid("Missing parent"))?;
    for p in parent.ancestors() {
        trusted(p, p == parent)?;
    }
    Ok(())
}

pub fn owned_file(file: &File, immutable: bool, limit: u64) -> Result<()> {
    let m = file
        .metadata()
        .map_err(|_| Error::invalid("File metadata unavailable"))?;
    check(
        m.is_file()
            && m.uid() == unsafe { libc::geteuid() }
            && m.mode() & 0o077 == 0
            && (!immutable || m.mode() & 0o777 == 0o400)
            && m.len() <= limit,
        "invalid_input",
        "Expected private owned regular file within size limit",
    )
}

pub fn read(path: &Path, immutable: bool, limit: u64) -> Result<Vec<u8>> {
    private_parent(path)?;
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
        .map_err(|_| Error::invalid("Private file unavailable"))?;
    owned_file(&file, immutable, limit)?;
    let mut bytes = Vec::new();
    file.take(limit + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| Error::invalid("File read failed"))?;
    check(
        bytes.len() as u64 <= limit,
        "invalid_input",
        "File exceeds size limit",
    )?;
    Ok(bytes)
}

pub fn storage(root: &Path) -> Result<PathBuf> {
    absolute(root)?;
    let target = root.join("tessera/jira/opencode-submissions");
    for p in target.ancestors() {
        match fs::symlink_metadata(p) {
            Ok(_) => trusted(p, p.starts_with(root))?,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
            Err(_) => return Err(Error::invalid("State path unavailable")),
        }
    }
    let mut paths: Vec<_> = target.ancestors().collect();
    paths.reverse();
    for p in paths {
        if !p.exists() {
            match DirBuilder::new().mode(0o700).create(p) {
                Ok(()) => {}
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {}
                Err(_) => return Err(Error::invalid("Cannot create private state")),
            }
        }
        trusted(p, p.starts_with(root))?;
    }
    Ok(target)
}

pub fn write(path: &Path, bytes: &[u8], immutable: bool) -> Result<()> {
    private_parent(path)?;
    let parent = path
        .parent()
        .ok_or_else(|| Error::invalid("Missing parent"))?;
    let mut pending = tempfile::NamedTempFile::new_in(parent)
        .map_err(|_| Error::invalid("Cannot stage private state"))?;
    pending
        .write_all(bytes)
        .map_err(|_| Error::invalid("Cannot write state"))?;
    pending
        .as_file()
        .set_permissions(fs::Permissions::from_mode(if immutable {
            0o400
        } else {
            0o600
        }))
        .map_err(|_| Error::invalid("Cannot protect state"))?;
    pending
        .as_file()
        .sync_all()
        .map_err(|_| Error::invalid("Cannot sync state"))?;
    if immutable {
        pending
            .persist_noclobber(path)
            .map_err(|_| Error::invalid("Submission publication failed"))?;
    } else {
        pending
            .persist(path)
            .map_err(|_| Error::invalid("Evidence publication failed"))?;
    }
    File::open(parent)
        .and_then(|f| f.sync_all())
        .map_err(|_| Error::invalid("State directory sync failed"))?;
    Ok(())
}

pub fn lock(path: &Path) -> Result<File> {
    private_parent(path)?;
    let f = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK)
        .open(path)
        .map_err(|_| Error::invalid("Cannot open private submission lock"))?;
    owned_file(&f, false, 1024)?;
    check(
        unsafe { libc::flock(f.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } == 0,
        "busy",
        "Submission is locked; no attempt was started",
    )?;
    Ok(f)
}
