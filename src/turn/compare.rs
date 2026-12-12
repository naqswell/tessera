//! Compare retained immutable endpoints, never the live index or a pair of patch texts.
use super::*;
use tokio::io::AsyncReadExt;

const LIMIT: u64 = 4 * 1024 * 1024;

pub(super) fn token(turn: &Turn) -> Option<String> {
    let tree = turn.after_tree.as_deref()?;
    if turn.status != "completed"
        || turn.error.is_some()
        || !matches!(tree.len(), 40 | 64)
        || !tree.bytes().all(|b| b.is_ascii_hexdigit())
    {
        return None;
    }
    Some(hash(&format!("{}\0{}\0{tree}", turn.id, turn.started_at)))
}

fn endpoints(root: &str, older: &str, newer: &str) -> Result<(String, String)> {
    let _lock = lock_file_wait(root, 1000)?;
    let store = load(root)?;
    let find = |key: &str| {
        store
            .iterations
            .iter()
            .enumerate()
            .find(|(_, t)| token(t).as_deref() == Some(key))
            .context("Snapshot unavailable; refresh history")
    };
    let (i, a) = find(older)?;
    let (j, b) = find(newer)?;
    ensure!(
        (a.started_at, i) < (b.started_at, j),
        "Choose two different turns, oldest first"
    );
    Ok((
        a.after_tree.clone().context("Missing tree")?,
        b.after_tree.clone().context("Missing tree")?,
    ))
}

// Numstat -z and patch sections are emitted by the same ordered diff queue.
// Paths come from the NUL-delimited fields, never from a quoted patch header.
fn files(bytes: &[u8]) -> Result<Vec<Value>> {
    if bytes.is_empty() {
        return Ok(vec![]);
    }
    let end = bytes
        .windows(2)
        .position(|s| s == [0, 0])
        .context("Missing snapshot statistics")?;
    let mut fields = std::str::from_utf8(&bytes[..end])?.split('\0');
    let mut rows = Vec::new();
    while let Some(field) = fields.next() {
        let mut parts = field.splitn(3, '\t');
        let plus = parts.next().context("Missing additions")?;
        let minus = parts.next().context("Missing deletions")?;
        let mut path = parts.next().context("Missing file name")?;
        let mut old = None;
        if path.is_empty() {
            old = Some(fields.next().context("Missing rename source")?);
            path = fields.next().context("Missing rename target")?;
        }
        rows.push(
            json!({"path":path,"old_path":old,"additions":plus.parse::<u64>().ok(),
            "deletions":minus.parse::<u64>().ok()}),
        );
    }
    let patch = &bytes[end + 2..];
    let mut starts = vec![];
    let mut offset = 0;
    for line in patch.split_inclusive(|b| *b == b'\n') {
        if line.starts_with(b"diff --git ") {
            starts.push(offset);
        }
        offset += line.len();
    }
    ensure!(
        starts.len() == rows.len() && starts.first() == Some(&0),
        "Unexpected snapshot patch layout"
    );
    starts.push(patch.len());
    for (row, range) in rows.iter_mut().zip(starts.windows(2)) {
        let data = &patch[range[0]..range[1]];
        row["patch"] = json!(std::str::from_utf8(data).ok().filter(|s| !s.contains('\0')));
    }
    Ok(rows)
}

pub(super) async fn run(root: &str, older: &str, newer: &str) -> Result<()> {
    let (a, b) = endpoints(root, older, newer)?;
    let (objects, real) = object_paths(root).await?;
    let mut child = Command::new("git")
        .args([
            "-C",
            root,
            "--no-replace-objects",
            "diff",
            "--no-ext-diff",
            "--no-textconv",
            "--no-color",
            "--find-renames",
            "--numstat",
            "-z",
            "--patch",
            "--src-prefix=a/",
            "--dst-prefix=b/",
            &a,
            &b,
            "--",
        ])
        .env("GIT_OBJECT_DIRECTORY", objects)
        .env("GIT_ALTERNATE_OBJECT_DIRECTORIES", real)
        .env("GIT_OPTIONAL_LOCKS", "0")
        .env("GIT_NO_LAZY_FETCH", "1")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .stdout(Stdio::piped())
        .kill_on_drop(true)
        .spawn()?;
    let mut bytes = vec![];
    tokio::time::timeout(Duration::from_secs(15), async {
        child
            .stdout
            .take()
            .context("Missing Git output")?
            .take(LIMIT + 1)
            .read_to_end(&mut bytes)
            .await?;
        if bytes.len() as u64 > LIMIT {
            return Ok::<_, anyhow::Error>(());
        }
        ensure!(
            child.wait().await?.success(),
            "Saved Git objects unavailable"
        );
        Ok(())
    })
    .await
    .context("Comparison timed out")??;
    // Capture/pruning must not wait for a long diff. Revalidate after I/O.
    ensure!(endpoints(root, older, newer)? == (a, b), "Snapshot changed");
    let mut result = json!({"version":1,"worktree":root,"older":older,"newer":newer});
    if bytes.len() as u64 > LIMIT {
        result["too_large"] = json!(true);
    } else {
        result["files"] = json!(files(&bytes)?);
    }
    println!("{result}");
    Ok(())
}
