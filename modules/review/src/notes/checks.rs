//! Human decisions are local, separate from immutable sent notes and receipts.
use super::*;
use std::collections::BTreeMap;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Request {
    id: String,
    token: String,
    decision: Option<String>,
}

#[derive(Serialize, Deserialize)]
struct Decision {
    fingerprint: String,
    fixed: bool,
    generation: u64,
}

fn read_text(path: &Path) -> Option<String> {
    const LIMIT: u64 = 4 * 1024 * 1024;
    let meta = path.symlink_metadata().ok()?;
    if !meta.is_file() || meta.len() > LIMIT {
        return None;
    }
    let mut text = String::new();
    File::open(path)
        .ok()?
        .take(LIMIT + 1)
        .read_to_string(&mut text)
        .ok()?;
    (text.len() <= LIMIT as usize && !text.contains('\0')).then_some(text)
}

// Last Turn line numbers refer to the stored unified patch, not source lines.
fn original(d: &Draft) -> Option<(usize, String)> {
    let a = &d.anchor;
    let side = side_for(a, &d.revision).ok()?;
    if side.source != "patch" {
        return Some((a.line_start as usize, a.excerpt.clone()));
    }
    let patch = read_text(Path::new(side.patch.as_ref()?))?;
    let lines: Vec<_> = patch.lines().collect();
    let first = a.line_start as usize - 1;
    let selected = lines.get(first..a.line_end as usize)?;
    if selected.join("\n") != a.excerpt {
        return None;
    }
    let old = a.side == "old";
    let mut start = None;
    let mut matches_path = false;
    for line in &lines[..first] {
        if line.starts_with("diff ") {
            start = None;
            matches_path = false;
        } else if let Some(header) = line.strip_prefix("@@ ") {
            let field = header.split_whitespace().nth(usize::from(!old))?;
            let number = field.strip_prefix(if old { '-' } else { '+' })?;
            start = Some(number.split(',').next()?.parse::<u32>().ok()? as usize);
        } else if let Some(row) = &mut start {
            if line.starts_with(' ') || line.starts_with(if old { '-' } else { '+' }) {
                *row += 1;
            }
        } else if let Some(path) = line.strip_prefix(if old { "--- a/" } else { "+++ b/" }) {
            matches_path = path.trim_end_matches('\t') == a.path;
        }
    }
    let excerpt = selected
        .iter()
        .map(|line| {
            line.strip_prefix(' ')
                .or_else(|| line.strip_prefix(if old { '-' } else { '+' }))
        })
        .collect::<Option<Vec<_>>>()?
        .join("\n");
    matches_path.then_some((start?, excerpt))
}

struct View {
    item: Value,
    content: Option<String>,
    fingerprint: String,
}

fn inspect(root: &str, d: &Draft, saved: Option<&Decision>, last: Option<&String>) -> Result<View> {
    validate_anchor(&d.anchor)?;
    let path = Path::new(root).join(&d.anchor.path);
    let content = path
        .canonicalize()
        .ok()
        .filter(|real| real == &path)
        .and_then(|real| read_text(&real));
    let source = original(d);
    let fingerprint = hash(&serde_json::to_string(&(
        root,
        d,
        &source,
        content.as_ref().map(|text| hash(text)),
    ))?);
    // Preserve existing decisions until a reminder actually gets accepted.
    let fingerprint = match last {
        Some(id) => hash(&format!("{fingerprint}:{id}")),
        None => fingerprint,
    };
    let token = hash(&serde_json::to_string(&(&fingerprint, saved))?);
    let decision = match saved {
        Some(s) if s.fingerprint != fingerprint => "recheck",
        Some(s) if s.fixed => "fixed",
        Some(_) => "open",
        None => "unchecked",
    };
    let mut item = json!({"id":d.id,"token":token,"decision":decision,"path":d.anchor.path,
        "text":d.text,"before":d.anchor.excerpt,"location":"unavailable","sent_at":d.sent_at,
        "revision":d.revision.label,"side":d.anchor.side});
    if let Some((line, before)) = source {
        item["before"] = json!(before);
        item["original_line"] = json!(line);
        if let Some(text) = &content {
            let lines: Vec<_> = text.lines().collect();
            let needle: Vec<_> = before.split('\n').collect();
            let mut hits = lines
                .windows(needle.len())
                .enumerate()
                .filter_map(|(i, span)| (span == needle).then_some(i + 1));
            let (location, target) = match (hits.next(), hits.next()) {
                (Some(_), Some(_)) => ("ambiguous", None),
                (Some(n), None) if n == line => ("same", Some(n)),
                (Some(n), None) => ("moved", Some(n)),
                _ if line > 0 && line <= lines.len() => ("changed", Some(line)),
                _ => ("missing", None),
            };
            item["location"] = json!(location);
            if let Some(n) = target {
                item["line"] = json!(n);
                let excerpt = lines[n - 1..lines.len().min(n - 1 + needle.len())].join("\n");
                if excerpt.len() <= MAX_EXCERPT {
                    item["current"] = json!(excerpt);
                }
            }
        }
    }
    Ok(View {
        item,
        content,
        fingerprint,
    })
}

fn reminders(store: &Store) -> BTreeMap<&String, &String> {
    store
        .comments
        .iter()
        .filter(|d| d.status == "sent")
        .filter_map(|d| Some((d.followup_of.as_ref()?, &d.id)))
        .collect()
}
fn read_decisions(root: &str) -> Result<BTreeMap<String, Decision>> {
    let path = store_file(root)?.with_extension("checks.json");
    Ok(if path.try_exists()? {
        serde_json::from_slice(&fs::read(&path)?)?
    } else {
        BTreeMap::new()
    })
}
pub(super) fn attention(root: &str) -> Result<()> {
    let _lock = lock_file(root)?;
    let store = load(root)?;
    let mut files = BTreeMap::<&str, [usize; 2]>::new();
    for d in store.comments.iter().filter(|d| d.status == "draft") {
        validate_anchor(&d.anchor)?;
        files.entry(&d.anchor.path).or_default()[0] += 1;
    }
    let (open, _) = unresolved(root, &store)?;
    for d in &open {
        files.entry(&d.anchor.path).or_default()[1] += 1;
    }
    println!("{}", json!({"version":1,"worktree":root,"files":files}));
    Ok(())
}

pub(super) fn unresolved(root: &str, store: &Store) -> Result<(Vec<Draft>, Vec<Value>)> {
    let decisions = read_decisions(root)?;
    let last = reminders(store);
    let mut rows = vec![];
    let mut tokens = vec![];
    for d in store
        .comments
        .iter()
        .filter(|d| d.status == "sent" && d.followup_of.is_none())
    {
        let Some(saved) = decisions.get(&d.id).filter(|s| !s.fixed) else {
            continue;
        };
        let view = inspect(root, d, Some(saved), last.get(&d.id).copied())?;
        if view.item["decision"] == "open" {
            rows.push(d.clone());
            tokens.push(view.item["token"].clone());
        }
    }
    Ok((rows, tokens))
}
pub(super) fn run(root: &str, request: Option<Request>, code: bool) -> Result<()> {
    let _lock = lock_file(root)?;
    let store = load(root)?;
    let path = store_file(root)?.with_extension("checks.json");
    let mut decisions = read_decisions(root)?;
    let last = reminders(&store);
    let mut sent: Vec<_> = store
        .comments
        .iter()
        .filter(|d| d.status == "sent" && d.followup_of.is_none())
        .collect();
    sent.sort_by_key(|d| std::cmp::Reverse(d.sent_at));
    let mut response = json!({"version":1,"worktree":root});
    if let Some(req) = request {
        let d = sent
            .iter()
            .find(|d| d.id == req.id)
            .context("Sent comment unavailable")?;
        let previous = decisions.get(&req.id);
        let view = inspect(root, d, previous, last.get(&d.id).copied())?;
        ensure!(
            view.item["token"] == req.token,
            "Code or decision changed. Refresh before reviewing."
        );
        response["id"] = json!(req.id);
        if code {
            ensure!(req.decision.is_none(), "Unexpected decision");
            response["code"] = json!(view.content.context("Source unavailable")?);
            response["line"] = view.item["line"].clone();
        } else {
            let fixed = match req.decision.as_deref() {
                Some("fixed") => true,
                Some("open") => false,
                _ => bail!("Expected fixed or open"),
            };
            ensure!(
                !fixed || view.item["location"] != "unavailable",
                "Cannot verify unavailable code"
            );
            let generation = previous
                .map_or(0, |s| s.generation)
                .checked_add(1)
                .context("Decision limit")?;
            decisions.insert(
                req.id,
                Decision {
                    fingerprint: view.fingerprint,
                    fixed,
                    generation,
                },
            );
            super::super::feedback::save(&path, &decisions)?;
        }
    } else {
        let items = sent
            .iter()
            .map(|d| {
                inspect(root, d, decisions.get(&d.id), last.get(&d.id).copied()).map(|v| v.item)
            })
            .collect::<Result<Vec<_>>>()?;
        response["items"] = json!(items);
    }
    println!("{response}");
    Ok(())
}
