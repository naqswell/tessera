#!/bin/sh
# Install native Plannotator plus a small manual command. No agent setup.
set -eu
[ "$#" -le 1 ] || { printf '%s\n' 'Usage: sh scripts/install.sh [--with-rex]' >&2; exit 2; }
case ${1-} in
    -h|--help) printf '%s\n' 'Usage: sh scripts/install.sh [--with-rex]' 'Installs native Plannotator if missing, links pln, and adds user bin to zsh PATH.'; exit 0 ;;
    ''|--with-rex) ;;
    *) printf '%s\n' 'Usage: sh scripts/install.sh [--with-rex]' >&2; exit 2 ;;
esac
command -v python3 >/dev/null 2>&1 || { printf '%s\n' 'Install Python 3 before running setup.' >&2; exit 1; }
if [ "${1-}" = '--with-rex' ]; then
    command -v rex >/dev/null 2>&1 || { printf '%s\n' 'Install Rex and its CLI before selecting --with-rex.' >&2; exit 1; }
fi
setup_root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
setup_bin="$HOME/.local/bin"
setup_shell="${ZDOTDIR:-$HOME}/.zshenv"
setup_runtime=${TESSERA_REVIEW_RUNTIME-}
setup_cargo=''
if [ -z "$setup_runtime" ]; then
    setup_cargo=$(command -v cargo || true)
    if [ -z "$setup_cargo" ] && [ -x "$HOME/.cargo/bin/cargo" ]; then setup_cargo="$HOME/.cargo/bin/cargo"; fi
    [ -n "$setup_cargo" ] || { printf '%s\n' 'Install Rust with rustup before building Tessera Review, or select TESSERA_REVIEW_RUNTIME explicitly.' >&2; exit 1; }
    setup_runtime="$setup_root/target/release/tessera-review"
else
    [ -x "$setup_runtime" ] || { printf '%s\n' 'TESSERA_REVIEW_RUNTIME must name an executable native runtime.' >&2; exit 1; }
fi
# Resolve relative overrides before probing or creating a persistent link.
setup_runtime=$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$setup_runtime")
if ! python3 - "$setup_bin/tessera-review" "$setup_runtime" <<'PY_LINK'
import os, sys
link, target = sys.argv[1:]
if os.path.lexists(link):
    owned = os.path.islink(link) and os.path.realpath(link) == target
    same = os.path.exists(link) and os.path.exists(target) and os.path.samefile(link, target)
    if not (owned or same):
        raise SystemExit(1)
PY_LINK
then
    printf '%s\n' 'A different tessera-review already exists; nothing overwritten.' >&2; exit 1
fi
# Preflight before building/installing dependencies, then recheck before editing.
setup_path_block() {
    python3 - "$setup_shell" "$1" <<'PY_SHELL'
import os, shutil, sys
from pathlib import Path
shell = Path(sys.argv[1])
marker = b'# Tessera Review: user commands'
block = b'''# Tessera Review: user commands
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac
'''
before = shell.read_bytes() if shell.is_file() else b''
lines = before.splitlines(keepends=True)
if marker in before:
    if before.count(marker) != 1 or not any(
        b''.join(lines[i:i + 5]) == block for i in range(len(lines))
    ):
        raise SystemExit('Partial or edited Tessera Review PATH block; repair it using docs/installation.md before rerunning setup.')
elif shell.is_symlink():
    raise SystemExit('Shell file is symlink-managed. Add the complete PATH block from docs/installation.md to its source, then rerun; setup will not modify the source.')
elif shell.exists() and not shell.is_file():
    raise SystemExit('Shell startup path is not a regular file; inspect it before rerunning setup.')
elif sys.argv[2] == 'install':
    shell.parent.mkdir(parents=True, exist_ok=True)
    backup = shell.with_name(shell.name + '.tessera-review.bak')
    if shell.exists() and not os.path.lexists(backup):
        shutil.copy2(shell, backup)
    descriptor = os.open(shell, os.O_WRONLY | os.O_APPEND | os.O_CREAT | os.O_NOFOLLOW, 0o666)
    with os.fdopen(descriptor, 'ab') as stream:
        stream.write(b'\n' + block)
PY_SHELL
}
setup_path_block check
if [ -e "$setup_bin/pln" ] || [ -L "$setup_bin/pln" ]; then
    if ! [ "$setup_bin/pln" -ef "$setup_root/bin/pln" ]; then
        printf '%s\n' 'A different pln already exists; nothing overwritten.' >&2; exit 1
    fi
fi
setup_existing=$(command -v pln || true)
if [ -n "$setup_existing" ] && ! [ "$setup_existing" -ef "$setup_root/bin/pln" ]; then
    printf '%s\n' 'A different pln is already on PATH; nothing shadowed.' >&2; exit 1
fi
setup_native=$(command -v plannotator || true)
if [ -n "$setup_native" ] && [ -e "$setup_bin/plannotator" ] && ! [ "$setup_native" -ef "$setup_bin/plannotator" ]; then
    printf '%s\n' 'Adding user bin would shadow an existing Plannotator; inspect the two installations first.' >&2; exit 1
fi
if [ -e "$setup_bin/plannotator" ] && ! [ -x "$setup_bin/plannotator" ]; then
    printf '%s\n' 'Existing Plannotator target is not executable; nothing overwritten.' >&2; exit 1
fi
if [ -n "$setup_cargo" ]; then
    (cd "$setup_root" && "$setup_cargo" build --release --locked)
fi
"$setup_runtime" native-feedback --probe | python3 -c 'import json,sys; v=json.load(sys.stdin); sys.exit(0 if v == {"protocol":"tessera-final-feedback","version":1} else 1)' || {
    printf '%s\n' 'The runtime does not support this final-feedback protocol; nothing installed.' >&2; exit 1;
}
if ! command -v plannotator >/dev/null 2>&1 && ! [ -x "$setup_bin/plannotator" ]; then
    setup_tmp=$(mktemp -t tessera-plannotator.XXXXXX)
    trap 'rm -f "$setup_tmp"' 0
    curl -fsSL https://raw.githubusercontent.com/backnotprop/plannotator/v0.29.26/scripts/install.sh -o "$setup_tmp"
    bash "$setup_tmp" --version v0.29.26 --minimal --non-interactive
fi
mkdir -p "$setup_bin"
if ! [ -e "$setup_bin/tessera-review" ] && ! [ -L "$setup_bin/tessera-review" ]; then ln -s "$setup_runtime" "$setup_bin/tessera-review"; fi
if ! [ -e "$setup_bin/pln" ]; then ln -s "$setup_root/bin/pln" "$setup_bin/pln"; fi
setup_path_block install
# Ask the native CLI for its effective data directory; do not duplicate its XDG/legacy rules.
if [ -z "$setup_native" ]; then setup_native="$setup_bin/plannotator"; fi
setup_data=$("$setup_native" data-dir)
python3 - "$setup_data" <<'PY_DEFAULTS'
import json, os, shutil, stat, sys, tempfile
from pathlib import Path
folder = Path(sys.argv[1])
if not folder.is_absolute():
    raise SystemExit('Native data-dir did not return an absolute path; no settings written.')
config = folder / 'config.json'
if config.is_symlink():
    raise SystemExit('Native config is symlink-managed; set updateCheck in its source manually.')
before = config.read_bytes() if config.exists() else None
value = json.loads(before) if before is not None else {}
if not isinstance(value, dict):
    raise SystemExit('Native config must be a JSON object; no settings written.')
if 'updateCheck' not in value:
    value['updateCheck'] = False
    folder.mkdir(parents=True, exist_ok=True)
    backup = config.with_name('config.json.tessera-review.bak')
    if before is not None and not os.path.lexists(backup):
        shutil.copy2(config, backup)
    descriptor, temporary = tempfile.mkstemp(prefix='.config.json.tessera-', dir=folder)
    try:
        with os.fdopen(descriptor, 'w', encoding='utf-8') as stream:
            json.dump(value, stream, ensure_ascii=False, indent=2)
            stream.write('\n')
        os.chmod(temporary, stat.S_IMODE(config.stat().st_mode) if before is not None else 0o600)
        if config.is_symlink() or (config.read_bytes() if config.exists() else None) != before:
            raise SystemExit('Native config changed during setup; rerun without concurrent settings edits.')
        os.replace(temporary, config)
    finally:
        Path(temporary).unlink(missing_ok=True)
    print('Native default: update notices off; existing settings preserved.')
else:
    print('Existing native update-notice choice preserved.')
PY_DEFAULTS
if [ "${1-}" = '--with-rex' ]; then python3 "$setup_root/scripts/rex-browser.py" install; fi
printf '%s\n' 'Ready. In a new zsh terminal run: pln --help' "For this shell, source: $setup_shell"
