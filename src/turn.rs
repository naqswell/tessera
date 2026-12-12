//! Last Turn iteration capture. Snapshots use a temporary Git index and an
//! isolated object directory, then persist self-contained patches.
use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    ffi::OsString,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
    process::Stdio,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::process::Command;

const STATE_VERSION: u8 = 1;
mod compare;

#[derive(Clone, Debug, Deserialize, Serialize)]
struct Change {
    status: String,
    path: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    old_path: Option<String>,
    #[serde(default)]
    additions: Option<u64>,
    #[serde(default)]
    deletions: Option<u64>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
struct Turn {
    id: String,
    harness: String,
    session: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    turn_id: Option<String>,
    // turn_id remains the latest execution for active-boundary matching.
    // Keep prior IDs too, so delayed terminals remain duplicates after idle.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    turn_ids: Vec<String>,
    status: String,
    started_at: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    stopped_at: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    ended_at: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    before_tree: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    after_tree: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    patch: Option<String>,
    #[serde(default)]
    files: Vec<Change>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    error: Option<String>,
    #[serde(default = "boundary_default")]
    boundary: String,
    #[serde(default)]
    referenced: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    assistant_message: Option<String>,
}

fn boundary_default() -> String {
    "unverified".into()
}

fn boundary_for(harness: &str) -> &'static str {
    match harness {
        "codex" => "prompt-stop",
        "opencode" => "execution-idle",
        _ => "unverified",
    }
}

#[derive(Deserialize, Serialize)]
struct Store {
    version: u8,
    worktree: String,
    iterations: Vec<Turn>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    admission: Option<Admission>,
}

/// One in-flight prompt, owned by the capture lock. This is not a queue: it
/// supplies identity during snapshot IO and is removed by the final store write.
#[derive(Deserialize, Serialize)]
struct Admission {
    harness: String,
    session: String,
    turn_id: Option<String>,
    started_at: u64,
}

#[derive(Clone, Deserialize, Serialize)]
struct Diagnostic {
    version: u8,
    worktree: String,
    event: String,
    session: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    harness: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    turn_id: Option<String>,
    assigned: Option<super::feedback::Target>,
    reason: String,
    at: u64,
}

#[derive(Deserialize)]
struct HookInput {
    #[serde(default)]
    session_id: Option<String>,
    #[serde(default)]
    session: Option<String>,
    #[serde(default)]
    cwd: Option<String>,
    #[serde(default)]
    hook_event_name: Option<String>,
    #[serde(default)]
    event: Option<String>,
    #[serde(default)]
    turn_id: Option<String>,
    #[serde(default)]
    last_assistant_message: Option<String>,
    #[serde(default)]
    reason: Option<String>,
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

fn hash(value: &str) -> String {
    Sha256::digest(value.as_bytes())
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

fn state_root() -> Result<PathBuf> {
    Ok(super::feedback::state_dir()?.join("last-turn"))
}

fn worktree_state(root: &str) -> Result<PathBuf> {
    Ok(state_root()?.join(hash(root)))
}

fn store_file(root: &str) -> Result<PathBuf> {
    Ok(state_root()?.join(format!("{}.json", hash(root))))
}

fn diagnostic_file(root: &str) -> Result<PathBuf> {
    Ok(state_root()?.join(format!("{}.diagnostic.json", hash(root))))
}

// Diagnostic writers do not need capture: in particular, an admission timeout
// must be reportable while another process holds capture. This short lock only
// covers local diagnostic IO and is never held while acquiring capture.
fn diagnostic_lock(root: &str) -> Result<File> {
    let file = diagnostic_file(root)?.with_extension("lock");
    super::feedback::parent_dir(&file)?;
    let mut options = OpenOptions::new();
    options.create(true).append(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let lock = options.open(file)?;
    lock.lock()?;
    Ok(lock)
}

fn write_diagnostic(
    root: &str,
    event: &str,
    harness: &str,
    session: &str,
    turn_id: Option<&str>,
    reason: &str,
    at: u64,
) {
    let Ok(_lock) = diagnostic_lock(root) else {
        return;
    };
    // Identity writers also hold diagnostic_lock. Check ownership here, not
    // before waiting for this lock or before an assignment transition.
    let Ok(target) = super::feedback::assigned_target(root) else {
        return;
    };
    let value = Diagnostic {
        version: 1,
        worktree: root.to_owned(),
        event: event.to_owned(),
        session: session.to_owned(),
        harness: Some(harness.to_owned()),
        turn_id: turn_id.map(str::to_owned),
        assigned: target.clone(),
        reason: reason.to_owned(),
        at,
    };
    if reason == "capture-incomplete" {
        if !diagnostic_owned(&value, target.as_ref())
            || !(event == "prompt" || terminal_event(event))
        {
            return;
        }
        let Ok(store) = load(root) else {
            return;
        };
        // Admission is authoritative during snapshot IO, even before the new
        // iteration exists. Otherwise retained IDs reject known older events.
        if stale_failure(&value, &store) {
            return;
        }
        if read_diagnostic(root).is_some_and(|previous| {
            previous.reason == "capture-incomplete"
                && diagnostic_owned(&previous, target.as_ref())
                && failure_relevant(&previous, &store)
        }) {
            return;
        }
    } else if read_diagnostic(root).is_some_and(|previous| {
        previous.reason == "capture-incomplete" && diagnostic_owned(&previous, target.as_ref())
    }) {
        return;
    }
    if let Ok(file) = diagnostic_file(root) {
        let _ = super::feedback::save(&file, &value);
    }
}

fn read_diagnostic(root: &str) -> Option<Diagnostic> {
    let file = diagnostic_file(root).ok()?;
    if !file.exists() {
        return None;
    }
    let value: Diagnostic = serde_json::from_slice(&fs::read(file).ok()?).ok()?;
    (value.version == 1 && value.worktree == root).then_some(value)
}

fn clear_hook_diagnostic(root: &str, baseline_started: Option<u64>) {
    let Ok(_lock) = diagnostic_lock(root) else {
        return;
    };
    if read_diagnostic(root).is_some_and(|diagnostic| {
        diagnostic.reason != "capture-incomplete"
            || baseline_started.is_some_and(|started| started > diagnostic.at)
    }) && let Ok(file) = diagnostic_file(root)
    {
        let _ = fs::remove_file(file);
    }
}

fn patch_dir(root: &str) -> Result<PathBuf> {
    Ok(worktree_state(root)?.join("patches"))
}

fn patch_file(root: &str, id: &str) -> Result<PathBuf> {
    Ok(patch_dir(root)?.join(format!("{id}.patch")))
}

fn lock_file(root: &str) -> Result<File> {
    let file = store_file(root)?.with_extension("lock");
    super::feedback::parent_dir(&file)?;
    let mut options = OpenOptions::new();
    options.create(true).append(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let lock = options.open(file)?;
    lock.try_lock()
        .context("Another Last Turn capture is in progress for this worktree; retry later")?;
    Ok(lock)
}

pub(crate) struct AssignmentChangeGuard {
    _capture: File,
    _diagnostic: File,
}

impl AssignmentChangeGuard {
    pub(crate) fn clear_diagnostic(&self, root: &str) {
        // The diagnostic lock is already held through the binding mutation.
        // Same-target rebinding must not erase an unresolved missed boundary.
        let Ok(target) = super::feedback::assigned_target(root) else {
            return;
        };
        if read_diagnostic(root).is_some_and(|diagnostic| {
            diagnostic.reason != "capture-incomplete"
                || !diagnostic_owned(&diagnostic, target.as_ref())
        }) && let Ok(file) = diagnostic_file(root)
        {
            let _ = fs::remove_file(file);
        }
    }
}

/// Identity writers take capture, then the short diagnostic IO lock, then try
/// the feedback binding/delivery lock without waiting on delivery. No diagnostic
/// writer takes capture or delivery, so native capture callbacks cannot invert.
pub(crate) fn assignment_change_lock(root: &str) -> Result<AssignmentChangeGuard> {
    let capture = lock_file(root)?;
    let diagnostic = diagnostic_lock(root)?;
    Ok(AssignmentChangeGuard {
        _capture: capture,
        _diagnostic: diagnostic,
    })
}

fn lock_file_wait(root: &str, wait_ms: u64) -> Result<File> {
    let deadline = now().saturating_add(wait_ms);
    loop {
        match lock_file(root) {
            Ok(lock) => return Ok(lock),
            Err(error) if now() < deadline => {
                std::thread::sleep(Duration::from_millis(50));
                let _ = error;
            }
            Err(error) => return Err(error),
        }
    }
}

fn load(root: &str) -> Result<Store> {
    let file = store_file(root)?;
    if !file.exists() {
        return Ok(Store {
            version: STATE_VERSION,
            worktree: root.to_owned(),
            iterations: Vec::new(),
            admission: None,
        });
    }
    let store: Store = serde_json::from_slice(&fs::read(&file)?)
        .context("Invalid Last Turn state; captures were not changed")?;
    ensure!(
        store.version == STATE_VERSION && store.worktree == root,
        "Invalid Last Turn state; captures were not changed"
    );
    Ok(store)
}

fn save_store(root: &str, store: &Store) -> Result<()> {
    ensure!(
        store.version == STATE_VERSION && store.worktree == root,
        "Invalid Last Turn state"
    );
    super::feedback::save(&store_file(root)?, store)
}

async fn git(root: &str, args: &[&str], timeout_secs: u64) -> Result<std::process::Output> {
    git_env(root, args, &[], None, timeout_secs).await
}

async fn git_env(
    root: &str,
    args: &[&str],
    envs: &[(&str, &Path)],
    stdin: Option<&Path>,
    timeout_secs: u64,
) -> Result<std::process::Output> {
    let mut command = Command::new("git");
    command
        .arg("-C")
        .arg(root)
        .args(args)
        .env("GIT_OPTIONAL_LOCKS", "0")
        .kill_on_drop(true);
    for (name, value) in envs {
        command.env(name, value);
    }
    if let Some(path) = stdin {
        command.stdin(Stdio::from(File::open(path)?));
    } else {
        command.stdin(Stdio::null());
    }
    let output = tokio::time::timeout(Duration::from_secs(timeout_secs), command.output())
        .await
        .context("Git snapshot command timed out")??;
    Ok(output)
}

async fn object_paths(root: &str) -> Result<(PathBuf, PathBuf)> {
    let result = git(
        root,
        &[
            "rev-parse",
            "--path-format=absolute",
            "--git-path",
            "objects",
        ],
        10,
    )
    .await?;
    ensure!(
        result.status.success(),
        "Cannot locate the repository object directory: {}",
        String::from_utf8_lossy(&result.stderr[..result.stderr.len().min(2048)])
    );
    let real = fs::canonicalize(String::from_utf8(result.stdout)?.trim())?;
    let folder = worktree_state(root)?;
    fs::create_dir_all(folder.join("objects"))?;
    fs::create_dir_all(folder.join("tmp"))?;
    Ok((folder.join("objects"), real))
}

fn snapshot_error(output: &std::process::Output, action: &str) -> String {
    format!(
        "Cannot {action}: {}",
        String::from_utf8_lossy(&output.stderr[..output.stderr.len().min(2048)])
    )
}

async fn snapshot_tree(root: &str, objects: &Path, real: &Path) -> Result<String> {
    let temp = worktree_state(root)?.join("tmp");
    let folder = tempfile::TempDir::new_in(&temp)?;
    let index = folder.path().join("index");
    let envs = [
        ("GIT_INDEX_FILE", index.as_path()),
        ("GIT_OBJECT_DIRECTORY", objects),
        ("GIT_ALTERNATE_OBJECT_DIRECTORIES", real),
    ];
    let empty = git_env(root, &["read-tree", "--empty"], &envs, None, 30).await?;
    ensure!(
        empty.status.success(),
        "{}",
        snapshot_error(&empty, "initialize a snapshot index")
    );
    let listed = git(
        root,
        &[
            "ls-files",
            "-z",
            "--cached",
            "--others",
            "--exclude-standard",
        ],
        60,
    )
    .await?;
    ensure!(
        listed.status.success(),
        "{}",
        snapshot_error(&listed, "list worktree files")
    );
    let mut paths = std::collections::BTreeSet::new();
    for field in listed.stdout.split(|byte| *byte == 0) {
        if field.is_empty() {
            continue;
        }
        paths.insert(
            String::from_utf8(field.to_vec())
                .context("The worktree contains a non-UTF-8 path; Last Turn is incomplete")?,
        );
    }

    let staged = git(root, &["ls-files", "-z", "--stage"], 60).await?;
    ensure!(
        staged.status.success(),
        "{}",
        snapshot_error(&staged, "read index modes")
    );
    let mut gitlinks = std::collections::BTreeMap::new();
    for field in staged.stdout.split(|byte| *byte == 0) {
        let entry = String::from_utf8_lossy(field);
        let Some(tab) = entry.find('\t') else {
            continue;
        };
        let meta = &entry[..tab];
        let path = entry[tab + 1..].to_owned();
        let mut parts = meta.split(' ');
        let (Some(mode), Some(object)) = (parts.next(), parts.next()) else {
            continue;
        };
        if mode == "160000" {
            gitlinks.insert(path, object.to_owned());
        }
    }
    for path in gitlinks.keys() {
        let checked = git(
            root,
            &[
                "diff-files",
                "--quiet",
                "--ignore-submodules=none",
                "--",
                path,
            ],
            60,
        )
        .await?;
        ensure!(
            checked.status.success(),
            "Unsupported dirty or changed submodule: {path}; Last Turn is incomplete"
        );
    }

    #[cfg(unix)]
    use std::os::unix::fs::PermissionsExt;
    let mut regular = Vec::new();
    let mut regular_modes = Vec::new();
    let mut index_lines = Vec::new();
    for path in &paths {
        let full = Path::new(root).join(path);
        let metadata = match fs::symlink_metadata(&full) {
            Ok(metadata) => metadata,
            Err(error) if error.kind() == io::ErrorKind::NotFound => continue,
            Err(error) => return Err(error.into()),
        };
        let file_type = metadata.file_type();
        if file_type.is_symlink() {
            let target = fs::read_link(&full)?;
            let mut value = tempfile::NamedTempFile::new_in(&temp)?;
            value.write_all(target.as_os_str().as_encoded_bytes())?;
            let result = git_env(
                root,
                &[
                    "hash-object",
                    "--no-filters",
                    "-w",
                    value
                        .path()
                        .to_str()
                        .context("Temporary path must be UTF-8")?,
                ],
                &envs,
                None,
                30,
            )
            .await?;
            ensure!(
                result.status.success(),
                "{}",
                snapshot_error(&result, "hash a symlink")
            );
            index_lines.push(format!(
                "120000 {}\t{path}",
                String::from_utf8(result.stdout)?.trim()
            ));
        } else if file_type.is_file() {
            ensure!(
                !path.contains('\n') && !path.contains('\t'),
                "A path with a newline or tab cannot be snapshotted"
            );
            regular.push(path.clone());
            #[cfg(unix)]
            let mode = if metadata.permissions().mode() & 0o111 != 0 {
                "100755"
            } else {
                "100644"
            };
            #[cfg(not(unix))]
            let mode = "100644";
            regular_modes.push(mode);
        } else if file_type.is_dir() {
            let Some(object) = gitlinks.get(path) else {
                bail!("Unsupported directory in the worktree snapshot: {path}");
            };
            index_lines.push(format!("160000 {object}\t{path}"));
        } else {
            bail!("Unsupported file type in the worktree snapshot: {path}");
        }
    }

    if !regular.is_empty() {
        let mut paths_file = tempfile::NamedTempFile::new_in(&temp)?;
        for path in &regular {
            writeln!(paths_file, "{path}")?;
        }
        let result = git_env(
            root,
            &["hash-object", "--no-filters", "-w", "--stdin-paths"],
            &envs,
            Some(paths_file.path()),
            120,
        )
        .await?;
        ensure!(
            result.status.success(),
            "{}",
            snapshot_error(&result, "hash worktree files")
        );
        let hash_output = String::from_utf8(result.stdout)?;
        let hashes: Vec<&str> = hash_output
            .lines()
            .map(str::trim)
            .filter(|line| !line.is_empty())
            .collect();
        ensure!(
            hashes.len() == regular.len(),
            "The snapshot hash count did not match the worktree file count"
        );
        for ((path, mode), object) in regular.iter().zip(regular_modes).zip(hashes) {
            index_lines.push(format!("{mode} {object}\t{path}"));
        }
    }

    let mut index_file = tempfile::NamedTempFile::new_in(&temp)?;
    for line in &index_lines {
        writeln!(index_file, "{line}")?;
    }
    let updated = git_env(
        root,
        &["update-index", "--index-info"],
        &envs,
        Some(index_file.path()),
        120,
    )
    .await?;
    ensure!(
        updated.status.success(),
        "{}",
        snapshot_error(&updated, "build the snapshot index")
    );
    let written = git_env(root, &["write-tree"], &envs, None, 30).await?;
    ensure!(
        written.status.success(),
        "Cannot write the snapshot tree: {}",
        String::from_utf8_lossy(&written.stderr[..written.stderr.len().min(2048)])
    );
    Ok(String::from_utf8(written.stdout)?.trim().to_owned())
}

async fn changes(
    root: &str,
    before: &str,
    after: &str,
    objects: &Path,
    real: &Path,
) -> Result<Vec<Change>> {
    let envs = [
        ("GIT_OBJECT_DIRECTORY", objects),
        ("GIT_ALTERNATE_OBJECT_DIRECTORIES", real),
    ];
    let numstat = git_env(
        root,
        &[
            "diff",
            "--numstat",
            "--no-ext-diff",
            "--no-textconv",
            "--no-color",
            before,
            after,
            "--",
        ],
        &envs,
        None,
        60,
    )
    .await?;
    ensure!(
        numstat.status.success(),
        "Cannot read snapshot statistics: {}",
        String::from_utf8_lossy(&numstat.stderr[..numstat.stderr.len().min(2048)])
    );
    let mut stats = std::collections::BTreeMap::new();
    for line in String::from_utf8_lossy(&numstat.stdout).lines() {
        let mut parts = line.split('\t');
        let additions = parts.next().and_then(|value| value.parse::<u64>().ok());
        let deletions = parts.next().and_then(|value| value.parse::<u64>().ok());
        let Some(path) = parts.next() else {
            continue;
        };
        stats.insert(path.to_owned(), (additions, deletions));
    }
    let names = git_env(
        root,
        &[
            "diff",
            "--name-status",
            "-z",
            "--no-ext-diff",
            "--no-textconv",
            before,
            after,
            "--",
        ],
        &envs,
        None,
        60,
    )
    .await?;
    ensure!(
        names.status.success(),
        "Cannot read snapshot files: {}",
        String::from_utf8_lossy(&names.stderr[..names.stderr.len().min(2048)])
    );
    let mut fields = names
        .stdout
        .split(|byte| *byte == 0)
        .map(|field| String::from_utf8_lossy(field).into_owned());
    let mut rows = Vec::new();
    while let Some(status) = fields.next() {
        if status.is_empty() {
            continue;
        }
        let path = fields.next().unwrap_or_default();
        let (path, old_path) = if status.starts_with('R') || status.starts_with('C') {
            let new_path = fields.next().unwrap_or_default();
            (new_path, Some(path))
        } else {
            (path, None)
        };
        let (additions, deletions) = stats.get(&path).copied().unwrap_or((None, None));
        rows.push(Change {
            status,
            path,
            old_path,
            additions,
            deletions,
        });
    }
    Ok(rows)
}

async fn capture_end(
    root: &str,
    turn: &mut Turn,
    status: &str,
    error: Option<String>,
) -> Result<()> {
    // A referenced artifact is immutable, including when assignment changes or
    // an error arrives during the idle grace period.
    if turn.referenced && turn.patch.is_some() {
        turn.status = status.into();
        if error.is_some() {
            turn.error = error;
        }
        turn.ended_at = Some(now());
        return Ok(());
    }
    let mut failure = error;
    let paths = object_paths(root).await;
    if let Ok((objects, real)) = paths {
        match snapshot_tree(root, &objects, &real).await {
            Ok(tree) => turn.after_tree = Some(tree),
            Err(error) => failure = Some(format!("Cannot capture the end snapshot: {error:#}")),
        }
        if let (Some(before), Some(after)) = (&turn.before_tree, &turn.after_tree) {
            let patch = git_env(
                root,
                &[
                    "diff",
                    "--binary",
                    "--full-index",
                    "--no-ext-diff",
                    "--no-textconv",
                    "--no-color",
                    before,
                    after,
                    "--",
                ],
                &[
                    ("GIT_OBJECT_DIRECTORY", objects.as_path()),
                    ("GIT_ALTERNATE_OBJECT_DIRECTORIES", real.as_path()),
                ],
                None,
                120,
            )
            .await;
            match patch {
                Ok(patch) if patch.status.success() => {
                    if patch.stdout.len() > 64 * 1024 * 1024 {
                        failure = Some(
                            "The snapshot patch is too large; this iteration is incomplete".into(),
                        );
                    } else {
                        let file = patch_file(root, &turn.id)?;
                        super::feedback::parent_dir(&file)?;
                        let mut temporary = tempfile::NamedTempFile::new_in(
                            file.parent().context("Patch has no parent directory")?,
                        )?;
                        temporary.as_file_mut().write_all(&patch.stdout)?;
                        temporary.persist(&file).map_err(|error| error.error)?;
                        turn.patch = Some(
                            file.to_str()
                                .context("Last Turn patch path must be UTF-8")?
                                .to_owned(),
                        );
                        match changes(root, before, after, &objects, &real).await {
                            Ok(rows) => turn.files = rows,
                            Err(error) => {
                                failure = Some(format!("Cannot read snapshot files: {error:#}"))
                            }
                        }
                    }
                }
                Ok(patch) => {
                    failure = Some(format!(
                        "Cannot create the snapshot patch: {}",
                        String::from_utf8_lossy(&patch.stderr[..patch.stderr.len().min(2048)])
                    ))
                }
                Err(error) => {
                    failure = Some(format!("Cannot create the snapshot patch: {error:#}"))
                }
            }
        } else if failure.is_none() {
            failure = Some("The iteration has no usable before/after snapshot".into());
        }
    } else if failure.is_none() {
        failure = Some("Cannot locate the Git object directory".into());
    }
    if let Some(error) = failure {
        turn.error = Some(error);
    }
    let has_patch = turn
        .patch
        .as_deref()
        .is_some_and(|patch| Path::new(patch).exists());
    turn.status = if turn.error.is_some() || !has_patch {
        if matches!(status, "interrupted" | "failed") {
            status.into()
        } else {
            "incomplete".into()
        }
    } else {
        status.into()
    };
    turn.ended_at = Some(now());
    Ok(())
}

fn active(store: &Store) -> Option<&Turn> {
    store
        .iterations
        .iter()
        .find(|turn| matches!(turn.status.as_str(), "running" | "stopping"))
}

fn active_mut(store: &mut Store) -> Option<&mut Turn> {
    store
        .iterations
        .iter_mut()
        .find(|turn| matches!(turn.status.as_str(), "running" | "stopping"))
}

fn observed_id(turn: &Turn, id: &str) -> bool {
    // The fallback reads records written before turn_ids was introduced.
    turn.turn_id.as_deref() == Some(id) || turn.turn_ids.iter().any(|saved| saved == id)
}

fn observe_id(turn: &mut Turn, id: &str) {
    if let Some(previous) = &turn.turn_id
        && !turn.turn_ids.contains(previous)
    {
        turn.turn_ids.push(previous.clone());
    }
    if !turn.turn_ids.iter().any(|saved| saved == id) {
        turn.turn_ids.push(id.to_owned());
    }
    turn.turn_id = Some(id.to_owned());
}

fn terminal_event(event: &str) -> bool {
    matches!(
        event,
        "idle" | "stop" | "interrupt" | "failed" | "error" | "end"
    )
}

fn terminal_id_matches(current: Option<&str>, incoming: Option<&str>) -> bool {
    current.is_none() || incoming.is_none() || current == incoming
}

fn diagnostic_owned(diagnostic: &Diagnostic, target: Option<&super::feedback::Target>) -> bool {
    let (Some(saved), Some(target)) = (&diagnostic.assigned, target) else {
        return false;
    };
    // Legacy diagnostics lack harness/turn_id. Only their saved assignment can
    // establish host identity; absent execution IDs retain session scope.
    let harness = diagnostic.harness.as_deref().unwrap_or(&saved.host);
    saved.session == diagnostic.session
        && assigned(&saved.host, &saved.session, target)
        && assigned(harness, &diagnostic.session, target)
}

fn diagnostic_matches_turn(diagnostic: &Diagnostic, turn: &Turn) -> bool {
    let target = super::feedback::Target {
        host: turn.harness.clone(),
        session: turn.session.clone(),
    };
    diagnostic_owned(diagnostic, Some(&target))
        && turn.started_at <= diagnostic.at
        && (diagnostic.event == "prompt"
            || (terminal_event(&diagnostic.event)
                && terminal_id_matches(turn.turn_id.as_deref(), diagnostic.turn_id.as_deref())))
}

fn stale_failure(diagnostic: &Diagnostic, store: &Store) -> bool {
    if let Some(admission) = &store.admission {
        return !diagnostic_matches_admission(diagnostic, admission);
    }
    if !terminal_event(&diagnostic.event) {
        return false;
    }
    let Some(id) = diagnostic.turn_id.as_deref() else {
        return false;
    };
    if active(store).is_some_and(|turn| diagnostic_matches_turn(diagnostic, turn)) {
        return false;
    }
    store.iterations.iter().any(|turn| {
        let target = super::feedback::Target {
            host: turn.harness.clone(),
            session: turn.session.clone(),
        };
        diagnostic_owned(diagnostic, Some(&target)) && observed_id(turn, id)
    })
}

fn failure_relevant(diagnostic: &Diagnostic, store: &Store) -> bool {
    if let Some(admission) = &store.admission {
        return diagnostic_matches_admission(diagnostic, admission);
    }
    if let Some(turn) = active(store) {
        diagnostic_matches_turn(diagnostic, turn)
    } else {
        // Preserve a missed initial prompt when there is no iteration to mark.
        // Once a later baseline exists, the old evidence no longer blocks it.
        !store
            .iterations
            .iter()
            .any(|turn| turn.started_at > diagnostic.at)
            && !stale_failure(diagnostic, store)
    }
}

fn diagnostic_matches_admission(diagnostic: &Diagnostic, admission: &Admission) -> bool {
    let target = super::feedback::Target {
        host: admission.harness.clone(),
        session: admission.session.clone(),
    };
    diagnostic_owned(diagnostic, Some(&target))
        && diagnostic.at >= admission.started_at
        && (diagnostic.event == "prompt"
            || (terminal_event(&diagnostic.event)
                && terminal_id_matches(
                    admission.turn_id.as_deref(),
                    diagnostic.turn_id.as_deref(),
                )))
}

/// Called only after taking capture. A remaining admission therefore belongs
/// to a process that failed before publishing its result. Never resume it using
/// a fresh baseline or merge a later prompt into its uncertain interval.
fn recover_admission(store: &mut Store) -> bool {
    let Some(admission) = store.admission.take() else {
        return false;
    };
    let error = "Prompt capture ended before its result was saved; the iteration is incomplete";
    if let Some(turn) = active_mut(store) {
        let same_session = turn.harness == admission.harness && turn.session == admission.session;
        let continuing = same_session
            && !turn.referenced
            && (turn.status == "running"
                || terminal_id_matches(turn.turn_id.as_deref(), admission.turn_id.as_deref()));
        if continuing {
            if let Some(id) = &admission.turn_id {
                observe_id(turn, id);
            }
            turn.status = "incomplete".into();
            turn.error = Some(error.into());
            turn.ended_at = Some(now());
            return true;
        }
        // Keep the prior reviewed bytes. A different prompt after observed
        // idle does not invalidate that earlier boundary.
        if same_session && turn.status == "stopping" {
            turn.status = if turn.patch.is_some() && turn.error.is_none() {
                "completed".into()
            } else {
                "incomplete".into()
            };
            turn.ended_at = turn.stopped_at;
        } else {
            turn.status = "incomplete".into();
            turn.error = Some(error.into());
            turn.ended_at = Some(now());
        }
    }
    store.iterations.push(Turn {
        id: uuid::Uuid::new_v4().to_string(),
        harness: admission.harness,
        session: admission.session,
        turn_ids: admission.turn_id.iter().cloned().collect(),
        turn_id: admission.turn_id,
        status: "incomplete".into(),
        started_at: admission.started_at,
        stopped_at: None,
        ended_at: Some(now()),
        before_tree: None,
        after_tree: None,
        patch: None,
        files: Vec::new(),
        error: Some(error.into()),
        boundary: "missing-baseline".into(),
        referenced: false,
        assistant_message: None,
    });
    true
}

fn apply_capture_failure(root: &str, store: &mut Store) -> bool {
    let Some(diagnostic) = read_diagnostic(root).filter(|d| d.reason == "capture-incomplete")
    else {
        return false;
    };
    let Ok(target) = super::feedback::assigned_target(root) else {
        return false;
    };
    if diagnostic_owned(&diagnostic, target.as_ref())
        && let Some(turn) = active_mut(store)
        && diagnostic_matches_turn(&diagnostic, turn)
    {
        turn.status = "incomplete".into();
        turn.error = Some(format!(
            "The {} capture could not acquire the worktree lock; a lifecycle boundary was missed",
            diagnostic.event
        ));
        turn.ended_at = Some(diagnostic.at);
        return true;
    }
    false
}

fn grace_ms() -> u64 {
    std::env::var("TESSERA_LAST_TURN_GRACE_MS")
        .ok()
        .and_then(|value| value.parse().ok())
        .unwrap_or(2000)
}

fn retention_limit() -> usize {
    std::env::var("TESSERA_LAST_TURN_LIMIT")
        .ok()
        .and_then(|value| value.parse().ok())
        .filter(|value| (1..=1000).contains(value))
        .unwrap_or(10)
}

fn finalize_stale(store: &mut Store) -> bool {
    let now = now();
    let grace = grace_ms();
    let stale = std::env::var("TESSERA_LAST_TURN_STALE_MS")
        .ok()
        .and_then(|value| value.parse::<u64>().ok())
        .unwrap_or(24 * 60 * 60 * 1000);
    let mut changed = false;
    for turn in &mut store.iterations {
        if turn.status == "running" && now.saturating_sub(turn.started_at) >= stale {
            turn.status = "incomplete".into();
            turn.error = Some("No lifecycle event was observed for this running iteration".into());
            turn.ended_at = Some(now);
            changed = true;
        }
        if turn.status == "stopping"
            && turn
                .stopped_at
                .is_some_and(|stopped| now.saturating_sub(stopped) >= grace)
        {
            let has_patch = turn
                .patch
                .as_deref()
                .is_some_and(|patch| Path::new(patch).exists());
            turn.status = if turn.error.is_some() || !has_patch {
                "incomplete".into()
            } else {
                "completed".into()
            };
            turn.ended_at = turn.stopped_at;
            changed = true;
        }
    }
    changed
}

async fn finalize_orphans(root: &str, store: &mut Store) -> Result<bool> {
    let target = super::feedback::assigned_target(root)?;
    let mut changed = false;
    for index in 0..store.iterations.len() {
        let turn = &store.iterations[index];
        if !matches!(turn.status.as_str(), "running" | "stopping") {
            continue;
        }
        let belongs = target.as_ref().is_some_and(|target| {
            target.session == turn.session && target.host.eq_ignore_ascii_case(&turn.harness)
        });
        if belongs {
            continue;
        }
        let turn = &mut store.iterations[index];
        capture_end(
            root,
            turn,
            "incomplete",
            Some("The worktree assignment changed before an idle boundary".into()),
        )
        .await?;
        changed = true;
    }
    Ok(changed)
}

fn prune_with_limit(store: &mut Store, limit: usize) -> Result<Vec<PathBuf>> {
    if store.iterations.len() <= limit {
        return Ok(Vec::new());
    }
    let mut order: Vec<(usize, u64)> = store
        .iterations
        .iter()
        .enumerate()
        .map(|(index, turn)| (index, turn.started_at))
        .collect();
    order.sort_by_key(|(_, started)| std::cmp::Reverse(*started));
    let keep: std::collections::HashSet<usize> = order
        .into_iter()
        .enumerate()
        .filter(|(rank, (index, _))| *rank < limit || store.iterations[*index].referenced)
        .map(|(_, (index, _))| index)
        .collect();
    let mut kept = Vec::new();
    let mut removed = Vec::new();
    for (index, turn) in store.iterations.drain(..).enumerate() {
        if keep.contains(&index) {
            kept.push(turn);
        } else if let Some(patch) = turn.patch {
            removed.push(PathBuf::from(patch));
        }
    }
    store.iterations = kept;
    Ok(removed)
}

fn session_of(input: &HookInput) -> Option<String> {
    input.session_id.clone().or_else(|| input.session.clone())
}

fn event_of(input: &HookInput, harness: &str) -> Option<String> {
    if let Some(event) = &input.event {
        return Some(event.to_ascii_lowercase());
    }
    let event = match harness {
        "codex" => input.hook_event_name.as_deref()?,
        _ => return None,
    };
    Some(
        match event {
            "UserPromptSubmit" => "prompt",
            "Stop" => "idle",
            "Interrupt" => "interrupt",
            "SessionEnd" => "end",
            _ => return None,
        }
        .into(),
    )
}

async fn worktree_from(cwd: Option<&str>) -> Result<Option<String>> {
    let dir = cwd
        .map(OsString::from)
        .unwrap_or(std::env::current_dir()?.into_os_string());
    Ok(super::feedback::worktree(Some(dir.as_os_str())).await.ok())
}

fn assigned(harness: &str, session: &str, target: &super::feedback::Target) -> bool {
    target.host.eq_ignore_ascii_case(harness) && target.session == session
}

async fn hook(harness: &str, _args: &[OsString]) -> Result<()> {
    let mut text = String::new();
    io::stdin().read_to_string(&mut text)?;
    ensure!(!text.trim().is_empty(), "Hook input is empty");
    let input: HookInput = serde_json::from_str(&text).context("Invalid hook payload")?;
    let event_started_at = now();
    let Some(event) = event_of(&input, harness) else {
        return Ok(());
    };
    let Some(session) = session_of(&input) else {
        return Ok(());
    };
    let Some(root) = worktree_from(input.cwd.as_deref()).await? else {
        return Ok(());
    };
    // All identity writers take capture. Delivery only updates metadata and
    // never changes the target, so its callback can capture without inversion.
    let wait_ms = std::env::var("TESSERA_LAST_TURN_LOCK_WAIT_MS")
        .ok()
        .and_then(|value| value.parse::<u64>().ok())
        .unwrap_or(30_000)
        .min(30_000);
    let _lock = match lock_file_wait(&root, wait_ms) {
        Ok(lock) => lock,
        Err(error) => {
            write_diagnostic(
                &root,
                &event,
                harness,
                &session,
                input.turn_id.as_deref(),
                "capture-incomplete",
                event_started_at,
            );
            return Err(error).context("Last Turn is incomplete: capture admission failed");
        }
    };
    let target = super::feedback::assigned_target(&root)?;
    if let Some(target) = &target {
        if !assigned(harness, &session, target) {
            write_diagnostic(
                &root,
                &event,
                harness,
                &session,
                input.turn_id.as_deref(),
                "session-mismatch",
                event_started_at,
            );
            return Ok(());
        }
    } else {
        write_diagnostic(
            &root,
            &event,
            harness,
            &session,
            input.turn_id.as_deref(),
            "not-assigned",
            event_started_at,
        );
        return Ok(());
    }
    let mut store = load(&root)?;
    recover_admission(&mut store);
    apply_capture_failure(&root, &mut store);
    finalize_stale(&mut store);
    if event == "prompt" {
        // Publish before orphan/end/baseline snapshots. The capture lock still
        // excludes readers and assignment changes; timeout writers use this
        // identity rather than the previous persisted active iteration.
        let turn_id = input.turn_id.clone().or_else(|| {
            active(&store)
                .filter(|turn| {
                    turn.harness == harness && turn.session == session && !turn.referenced
                })
                .and_then(|turn| turn.turn_id.clone())
        });
        store.admission = Some(Admission {
            harness: harness.into(),
            session: session.clone(),
            turn_id,
            started_at: event_started_at,
        });
        // A failed write stops admission before snapshot IO. The previous
        // atomic store remains available for recovery/retry.
        save_store(&root, &store)?;
    }
    finalize_orphans(&root, &mut store).await?;
    if event != "prompt"
        && active(&store).is_some_and(|turn| {
            !terminal_id_matches(turn.turn_id.as_deref(), input.turn_id.as_deref())
        })
    {
        // A delayed terminal event must not close a newer execution. Hooks
        // without turn IDs retain their session-scoped boundary semantics.
        save_store(&root, &store)?;
        return Ok(());
    }
    if terminal_event(&event)
        && let Some(turn) = active_mut(&mut store)
        && let Some(id) = &input.turn_id
    {
        observe_id(turn, id);
    }
    match event.as_str() {
        "prompt" => {
            let mut resume = false;
            if let Some(index) = store
                .iterations
                .iter()
                .position(|turn| matches!(turn.status.as_str(), "running" | "stopping"))
            {
                let same_session = store.iterations[index].session == session;
                let stopped = store.iterations[index].status == "stopping";
                let referenced = store.iterations[index].referenced;
                let different_turn = store.iterations[index].turn_id.is_some()
                    && input.turn_id.is_some()
                    && store.iterations[index].turn_id != input.turn_id;
                if !same_session || (stopped && different_turn) || referenced {
                    let turn = &mut store.iterations[index];
                    if (stopped && different_turn) || (referenced && stopped) {
                        turn.status = if turn.patch.is_some() && turn.error.is_none() {
                            "completed".into()
                        } else {
                            "incomplete".into()
                        };
                        turn.ended_at = turn.stopped_at.or(Some(now()));
                    } else {
                        capture_end(
                            &root,
                            turn,
                            "incomplete",
                            Some("The model session was reassigned before an idle boundary".into()),
                        )
                        .await?;
                    }
                } else {
                    resume = true;
                }
            }
            if resume {
                if let Some(turn) = active_mut(&mut store) {
                    turn.status = "running".into();
                    turn.assistant_message = None;
                    turn.stopped_at = None;
                    turn.ended_at = None;
                    turn.after_tree = None;
                    if let Some(patch) = turn.patch.take() {
                        let _ = fs::remove_file(patch);
                    }
                    turn.files.clear();
                    turn.error = None;
                    if let Some(id) = &input.turn_id {
                        observe_id(turn, id);
                    }
                }
            } else {
                let captured = match object_paths(&root).await {
                    Ok((objects, real)) => snapshot_tree(&root, &objects, &real).await,
                    Err(error) => Err(error),
                };
                let (tree, error) = match captured {
                    Ok(tree) => (Some(tree), None),
                    Err(error) => (
                        None,
                        Some(format!(
                            "The initial worktree snapshot was unavailable: {error:#}"
                        )),
                    ),
                };
                let turn = Turn {
                    id: uuid::Uuid::new_v4().to_string(),
                    harness: harness.into(),
                    session,
                    turn_id: input.turn_id.clone(),
                    turn_ids: input.turn_id.iter().cloned().collect(),
                    status: if tree.is_some() {
                        "running"
                    } else {
                        "incomplete"
                    }
                    .into(),
                    started_at: event_started_at,
                    stopped_at: None,
                    ended_at: None,
                    before_tree: tree,
                    after_tree: None,
                    patch: None,
                    files: Vec::new(),
                    error,
                    boundary: boundary_for(harness).into(),
                    referenced: false,
                    assistant_message: None,
                };
                store.iterations.push(turn);
            }
        }
        "idle" | "stop" => {
            if let Some(turn) = active_mut(&mut store) {
                if turn.status == "running" {
                    capture_end(&root, turn, "stopping", None).await?;
                    if std::env::var("TESSERA_CAPTURE_AGENT_MESSAGE").as_deref() == Ok("1") {
                        turn.assistant_message = input
                            .last_assistant_message
                            .clone()
                            .filter(|text| !text.trim().is_empty() && text.len() <= 16384);
                    }
                    turn.stopped_at = Some(now());
                }
            } else {
                let duplicate = input.turn_id.as_ref().is_some_and(|turn_id| {
                    store.iterations.iter().any(|turn| {
                        turn.session == session
                            && turn.harness == harness
                            && observed_id(turn, turn_id)
                    })
                });
                if !duplicate && input.turn_id.is_some() {
                    store.iterations.push(Turn {
                        id: uuid::Uuid::new_v4().to_string(),
                        harness: harness.into(),
                        session,
                        turn_id: input.turn_id.clone(),
                        turn_ids: input.turn_id.iter().cloned().collect(),
                        status: "incomplete".into(),
                        started_at: now(),
                        stopped_at: None,
                        ended_at: Some(now()),
                        before_tree: None,
                        after_tree: None,
                        patch: None,
                        files: Vec::new(),
                        error: Some(
                            "No baseline was available for this turn; the iteration is incomplete"
                                .into(),
                        ),
                        boundary: "missing-baseline".into(),
                        referenced: false,
                        assistant_message: None,
                    });
                }
            }
        }
        "interrupt" => {
            if let Some(index) = store
                .iterations
                .iter()
                .position(|turn| matches!(turn.status.as_str(), "running" | "stopping"))
            {
                {
                    let turn = &mut store.iterations[index];
                    turn.status = "interrupted".into();
                    turn.error = Some("The turn was interrupted".into());
                    turn.ended_at = Some(now());
                }
                save_store(&root, &store)?;
                let turn = &mut store.iterations[index];
                capture_end(
                    &root,
                    turn,
                    "interrupted",
                    Some("The turn was interrupted".into()),
                )
                .await?;
            }
        }
        "failed" | "error" => {
            if let Some(turn) = active_mut(&mut store) {
                capture_end(
                    &root,
                    turn,
                    "failed",
                    Some(
                        input
                            .reason
                            .clone()
                            .or(input.last_assistant_message.clone())
                            .unwrap_or_else(|| "The harness reported an execution error".into()),
                    ),
                )
                .await?;
            }
        }
        "end" => {
            if let Some(turn) = active_mut(&mut store) {
                if turn.status == "stopping" {
                    let has_patch = turn
                        .patch
                        .as_deref()
                        .is_some_and(|patch| Path::new(patch).exists());
                    turn.status = if has_patch && turn.error.is_none() {
                        "completed".into()
                    } else {
                        "incomplete".into()
                    };
                    turn.ended_at = turn.stopped_at.or(Some(now()));
                } else {
                    // SessionEnd is limited to three seconds by Codex; do not
                    // start a long snapshot that would be killed mid-write.
                    turn.status = "incomplete".into();
                    turn.error = Some("The session ended before an idle boundary".into());
                    turn.ended_at = Some(now());
                    save_store(&root, &store)?;
                }
            }
        }
        _ => {}
    }
    apply_capture_failure(&root, &mut store);
    store.admission = None;
    let removed = prune_with_limit(&mut store, retention_limit())?;
    save_store(&root, &store)?;
    for path in removed {
        let _ = fs::remove_file(path);
    }
    // A later ID-less idle must not erase evidence of a missed prompt. Keep
    // admission failures visible until a new baseline starts after the failure
    // rather than merely rebinding. Also preserve failures written while this
    // hook was capturing.
    clear_hook_diagnostic(
        &root,
        (event == "prompt")
            .then(|| active(&store).map(|turn| turn.started_at))
            .flatten(),
    );
    Ok(())
}

fn view(turn: &Turn) -> Value {
    let patch_exists = turn
        .patch
        .as_deref()
        .is_some_and(|patch| Path::new(patch).exists());
    json!({
        "id": turn.id,
        "harness": turn.harness,
        "session": turn.session,
        "turn_id": turn.turn_id,
        "turn_ids": turn.turn_ids,
        "status": turn.status,
        "started_at": turn.started_at,
        "stopped_at": turn.stopped_at,
        "ended_at": turn.ended_at,
        "snapshot": compare::token(turn),
        "patch": turn.patch,
        "patch_exists": patch_exists,
        "files": turn.files,
        "error": turn.error,
        "boundary": turn.boundary,
        "referenced": turn.referenced,
    })
}

fn list_summary(store: &Store) -> Vec<Value> {
    let mut turns: Vec<&Turn> = store.iterations.iter().rev().collect();
    turns.sort_by_key(|turn| std::cmp::Reverse(turn.started_at));
    turns.iter().map(|turn| view(turn)).collect()
}

async fn current(root: &str, json_output: bool) -> Result<()> {
    let _lock = lock_file_wait(root, 1000)?;
    let mut store = load(root)?;
    let mut changed = recover_admission(&mut store);
    changed |= apply_capture_failure(root, &mut store);
    changed |= finalize_orphans(root, &mut store).await?;
    changed |= finalize_stale(&mut store);
    if changed {
        save_store(root, &store)?;
    }
    let latest = store.iterations.iter().max_by_key(|turn| turn.started_at);
    let active = active(&store);
    if json_output {
        let target = super::feedback::assigned_target(root)?;
        println!(
            "{}",
            json!({
                "version": 1,
                "worktree": root,
                "assigned": target,
                "pending_message": super::feedback::pending_message(root),
                "last_message": store.iterations.iter().rev().find_map(|turn| {
                    if turn.status != "completed" || !assigned(&turn.harness, &turn.session, target.as_ref()?) { return None; }
                    turn.assistant_message.as_ref().map(|body| json!({
                        "host":turn.harness,"session":turn.session,"body":body,"turn":turn.id
                    }))
                }),
                "last_ignored": read_diagnostic(root),
                "current": active.map(view),
                "latest": latest.map(view),
                "iterations": list_summary(&store),
                "count": store.iterations.len(),
            })
        );
        return Ok(());
    }
    match latest {
        Some(turn) => println!(
            "{} {} · {} · {} file(s)",
            turn.status,
            turn.harness,
            turn.session,
            turn.files.len()
        ),
        None => {
            println!("No Last Turn iterations captured for {root}");
            if let Some(diagnostic) = read_diagnostic(root) {
                if let Some(assigned) = diagnostic.assigned {
                    println!(
                        "Last {} from {} was ignored: {} (assigned {} {})",
                        diagnostic.event,
                        diagnostic.session,
                        diagnostic.reason,
                        assigned.host,
                        assigned.session
                    );
                } else {
                    println!(
                        "Last {} from {} was ignored: {} (no agent assigned)",
                        diagnostic.event, diagnostic.session, diagnostic.reason
                    );
                }
            }
        }
    }
    if latest.is_some()
        && let Some(diagnostic) = read_diagnostic(root)
        && diagnostic.reason == "capture-incomplete"
    {
        println!(
            "Incomplete: {} capture for {} could not acquire the worktree lock.",
            diagnostic.event, diagnostic.session
        );
    }
    if let Some(turn) = active {
        println!("Running: {} (started {})", turn.id, turn.started_at);
    }
    Ok(())
}

async fn list(root: &str, json_output: bool) -> Result<()> {
    let _lock = lock_file_wait(root, 1000)?;
    let mut store = load(root)?;
    let mut changed = recover_admission(&mut store);
    changed |= apply_capture_failure(root, &mut store);
    changed |= finalize_orphans(root, &mut store).await?;
    changed |= finalize_stale(&mut store);
    if changed {
        save_store(root, &store)?;
    }
    if json_output {
        println!(
            "{}",
            json!({
                "version": 1,
                "worktree": root,
                "limit": retention_limit(),
                "last_ignored": read_diagnostic(root),
                "iterations": list_summary(&store),
            })
        );
        return Ok(());
    }
    for turn in list_summary(&store) {
        println!(
            "{} {} · {} · {} file(s)",
            turn["status"].as_str().unwrap_or(""),
            turn["id"].as_str().unwrap_or(""),
            turn["harness"].as_str().unwrap_or(""),
            turn["files"].as_array().map(Vec::len).unwrap_or(0)
        );
    }
    Ok(())
}

async fn patch(root: &str, id: &str) -> Result<()> {
    let _lock = lock_file(root)?;
    let mut store = load(root)?;
    finalize_stale(&mut store);
    let turn = store
        .iterations
        .iter()
        .find(|turn| turn.id == id)
        .context("Unknown Last Turn iteration")?;
    let patch = turn
        .patch
        .as_deref()
        .context("This iteration has no patch")?;
    io::stdout().write_all(&fs::read(patch)?)?;
    Ok(())
}

async fn reference(root: &str, id: &str, referenced: bool) -> Result<()> {
    let _lock = lock_file(root)?;
    let mut store = load(root)?;
    let turn = store
        .iterations
        .iter_mut()
        .find(|turn| turn.id == id)
        .context("Unknown Last Turn iteration")?;
    turn.referenced = referenced;
    let removed = prune_with_limit(&mut store, retention_limit())?;
    save_store(root, &store)?;
    for path in removed {
        let _ = fs::remove_file(path);
    }
    Ok(())
}

/// Validate and pin a note's actual saved iteration while holding off retention
/// and recapture. The caller keeps this guard through excerpt validation/save.
/// Persist the pin first: a failed draft write may over-retain, never lose data.
pub(crate) fn reference_note(root: &str, id: &str, patches: &[&str]) -> Result<File> {
    let lock = lock_file(root)?;
    let mut store = load(root)?;
    let turn = store
        .iterations
        .iter_mut()
        .find(|turn| turn.id == id)
        .context("Unknown Last Turn iteration")?;
    let patch = turn
        .patch
        .as_deref()
        .context("This iteration has no patch")?;
    ensure!(
        Path::new(patch).is_file() && !patches.is_empty() && patches.iter().all(|p| *p == patch),
        "Last Turn note must use the iteration's saved patch"
    );
    turn.referenced = true;
    save_store(root, &store)?;
    Ok(lock)
}

async fn dispatch(root: &str, args: &[OsString]) -> Result<()> {
    match args.first().and_then(|arg| arg.to_str()) {
        Some("hook") if args.len() == 2 => {
            let harness = args[1].to_str().context("Invalid harness")?;
            ensure!(
                harness == "codex" || harness == "opencode",
                "Unsupported Last Turn harness"
            );
            hook(harness, &args[2..]).await
        }
        Some("current") => current(root, args.iter().any(|arg| arg == "--json")).await,
        Some("list" | "ls") => list(root, args.iter().any(|arg| arg == "--json")).await,
        Some("compare") if args.len() == 3 => {
            compare::run(
                root,
                args[1].to_str().context("Invalid older snapshot")?,
                args[2].to_str().context("Invalid newer snapshot")?,
            )
            .await
        }
        Some("patch") if args.len() == 2 => {
            patch(root, args[1].to_str().context("Invalid iteration id")?).await
        }
        Some("reference") if args.len() == 2 => {
            reference(
                root,
                args[1].to_str().context("Invalid iteration id")?,
                true,
            )
            .await
        }
        Some("unreference") if args.len() == 2 => {
            reference(
                root,
                args[1].to_str().context("Invalid iteration id")?,
                false,
            )
            .await
        }
        _ => bail!(
            "Usage: tessera-review turn current|list|compare OLD NEW|patch ID|reference ID|unreference ID|hook HARNESS"
        ),
    }
}

pub async fn entry(args: &[OsString]) -> Result<()> {
    if args.first().and_then(|arg| arg.to_str()) == Some("hook") {
        let harness = args
            .get(1)
            .and_then(|arg| arg.to_str())
            .context("Invalid harness")?;
        ensure!(
            harness == "codex" || harness == "opencode",
            "Unsupported Last Turn harness"
        );
        return hook(harness, &args[2..]).await;
    }
    let root = super::feedback::worktree(None).await?;
    dispatch(&root, args).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn retention_keeps_limit_and_referenced_patches() {
        let root = tempfile::TempDir::new().unwrap();
        let worktree = root.path().join("worktree");
        fs::create_dir(&worktree).unwrap();
        let tree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904";
        let mut store = Store {
            version: 1,
            worktree: worktree.to_str().unwrap().into(),
            iterations: Vec::new(),
            admission: None,
        };
        let folder = root.path().join("patches");
        fs::create_dir_all(&folder).unwrap();
        for index in 0..4 {
            let patch = folder.join(format!("{index}.patch"));
            fs::write(&patch, "patch").unwrap();
            store.iterations.push(Turn {
                id: index.to_string(),
                harness: "codex".into(),
                session: "s".into(),
                turn_id: None,
                turn_ids: Vec::new(),
                status: "completed".into(),
                started_at: index,
                stopped_at: None,
                ended_at: None,
                before_tree: Some(tree.into()),
                after_tree: Some(tree.into()),
                patch: Some(patch.to_str().unwrap().into()),
                files: Vec::new(),
                error: None,
                boundary: "unverified".into(),
                referenced: index == 0,
                assistant_message: None,
            });
        }
        let removed = prune_with_limit(&mut store, 2).unwrap();
        for path in removed {
            let _ = fs::remove_file(path);
        }
        assert!(store.iterations.iter().any(|turn| turn.id == "0"));
        assert!(store.iterations.iter().any(|turn| turn.id == "3"));
        assert_eq!(store.iterations.len(), 3);
        assert!(!folder.join("1.patch").exists());
        assert!(folder.join("2.patch").exists());
    }

    #[test]
    fn abandoned_steering_keeps_the_first_baseline_and_recovers_once() {
        let mut store: Store = serde_json::from_value(json!({
            "version": 1, "worktree": "/fixture",
            "iterations": [{
                "id": "first-iteration", "harness": "codex", "session": "session",
                "turn_id": "A", "turn_ids": ["A"], "status": "running",
                "started_at": 10, "before_tree": "original-baseline",
            }],
            "admission": {
                "harness": "codex", "session": "session", "turn_id": "B",
                "started_at": 20,
            },
        }))
        .unwrap();
        assert!(recover_admission(&mut store));
        assert!(!recover_admission(&mut store));
        assert_eq!(store.iterations.len(), 1);
        let turn = &store.iterations[0];
        assert_eq!(turn.id, "first-iteration");
        assert_eq!(turn.before_tree.as_deref(), Some("original-baseline"));
        assert_eq!(turn.turn_ids, ["A", "B"]);
        assert_eq!(turn.status, "incomplete");
        assert!(store.admission.is_none());
    }

    #[test]
    fn diagnostic_identity_follows_terminal_rules_and_legacy_provenance() {
        let turn: Turn = serde_json::from_value(json!({
            "id": "iteration", "harness": "codex", "session": "session",
            "turn_id": "B", "status": "running", "started_at": 10,
        }))
        .unwrap();
        let legacy: Diagnostic = serde_json::from_value(json!({
            "version": 1, "worktree": "/fixture", "event": "idle",
            "session": "session", "assigned": {"host": "codex", "session": "session"},
            "reason": "capture-incomplete", "at": 20,
        }))
        .unwrap();
        // Absent fields remain readable, with conservative session scope.
        assert!(diagnostic_matches_turn(&legacy, &turn));
        for event in ["idle", "stop", "interrupt", "end", "error", "failed"] {
            let mut failure = legacy.clone();
            failure.event = event.into();
            failure.harness = Some("codex".into());
            failure.turn_id = Some("A".into());
            assert!(!diagnostic_matches_turn(&failure, &turn), "{event}");
            failure.turn_id = Some("B".into());
            assert!(diagnostic_matches_turn(&failure, &turn), "{event}");
            failure.harness = Some("opencode".into());
            assert!(!diagnostic_matches_turn(&failure, &turn), "{event}");
        }
        let mut steering = legacy.clone();
        steering.event = "prompt".into();
        steering.turn_id = Some("C".into());
        assert!(diagnostic_matches_turn(&steering, &turn));
        steering.at = 9;
        assert!(!diagnostic_matches_turn(&steering, &turn));
        let mut unbound = legacy.clone();
        unbound.assigned = None;
        assert!(!diagnostic_matches_turn(&unbound, &turn));
        let mut foreign = legacy;
        foreign.assigned.as_mut().unwrap().session = "other".into();
        assert!(!diagnostic_matches_turn(&foreign, &turn));
    }

    #[test]
    fn hook_events_are_normalized_and_sessions_must_match() {
        let codex = HookInput {
            session_id: Some("s".into()),
            session: None,
            cwd: None,
            hook_event_name: Some("UserPromptSubmit".into()),
            event: None,
            turn_id: Some("t".into()),
            last_assistant_message: None,
            reason: None,
        };
        assert_eq!(event_of(&codex, "codex").as_deref(), Some("prompt"));
        let opencode = HookInput {
            session_id: Some("s".into()),
            session: None,
            cwd: None,
            hook_event_name: None,
            event: Some("idle".into()),
            turn_id: None,
            last_assistant_message: None,
            reason: None,
        };
        assert_eq!(event_of(&opencode, "opencode").as_deref(), Some("idle"));
        let target = super::super::feedback::Target {
            host: "codex".into(),
            session: "s".into(),
        };
        assert!(assigned("Codex", "s", &target));
        assert!(!assigned("codex", "other", &target));
    }
}
