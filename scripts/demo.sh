#!/bin/sh
set -eu
umask 077
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
unset TESSERA_JIRA_DEMO_HANDOFF
case "${1:-}" in
  "") ;;
  --with-handoff)
    if [ "$#" -ne 1 ]; then
      echo "Usage: sh scripts/demo.sh [--with-handoff]" >&2
      exit 1
    fi
    TESSERA_JIRA_DEMO_HANDOFF="$root/handoff/target/debug/tessera-jira-handoff"
    if [ ! -x "$TESSERA_JIRA_DEMO_HANDOFF" ]; then
      echo "Build the optional handoff module first: cargo build --locked --manifest-path handoff/Cargo.toml" >&2
      exit 1
    fi
    export TESSERA_JIRA_DEMO_HANDOFF
    ;;
  *)
    echo "Usage: sh scripts/demo.sh [--with-handoff]" >&2
    exit 1
    ;;
esac
binary=${TESSERA_JIRA_DEMO_BINARY:-"$root/access/target/debug/tessera-jira-access"}
if [ ! -x "$binary" ]; then
  echo "Build the access module first: cargo build --locked --manifest-path access/Cargo.toml" >&2
  exit 1
fi
command -v nvim >/dev/null 2>&1 || { echo "Neovim is required." >&2; exit 1; }
if [ -z "${TESSERA_UI_CORE:-}" ] || [ ! -f "$TESSERA_UI_CORE/lua/tessera_ui_core/init.lua" ]; then
  echo "Set TESSERA_UI_CORE to the Tessera UI Core API 1 checkout directory." >&2
  exit 1
fi
TESSERA_UI_CORE=$(CDPATH= cd -- "$TESSERA_UI_CORE" && pwd -P)
export TESSERA_UI_CORE
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/tessera-jira-demo.XXXXXXXX")
sandbox=$(CDPATH= cd -- "$sandbox" && pwd -P)
trap 'rm -rf -- "$sandbox"' EXIT HUP INT TERM
mkdir -p "$sandbox/config" "$sandbox/data" "$sandbox/state" "$sandbox/cache" "$sandbox/project"
export XDG_CONFIG_HOME="$sandbox/config"
export XDG_DATA_HOME="$sandbox/data"
export XDG_STATE_HOME="$sandbox/state"
export XDG_CACHE_HOME="$sandbox/cache"
export TESSERA_JIRA_DEMO_ROOT="$root"
export TESSERA_JIRA_DEMO_BINARY="$binary"
export TESSERA_JIRA_DEMO_PROJECT="$sandbox/project"
nvim -u NONE -i NONE -n \
  -c 'lua dofile(vim.env.TESSERA_JIRA_DEMO_ROOT .. "/scripts/demo.lua")'
