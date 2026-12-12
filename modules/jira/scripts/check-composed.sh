#!/bin/sh
set -eu
umask 077
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/tessera-jira-check.XXXXXXXX")
sandbox=$(CDPATH= cd -- "$sandbox" && pwd -P)
trap 'rm -rf -- "$sandbox"' EXIT HUP INT TERM
mkdir -p "$sandbox/config" "$sandbox/data" "$sandbox/state" "$sandbox/cache"
if [ -n "${TESSERA_JIRA_TEST_HOST_CONFIG:-}" ]; then
  test -f "$TESSERA_JIRA_TEST_HOST_CONFIG/init.lua"
  test -f "$TESSERA_JIRA_TEST_HOST_CONFIG/tests/panel_test_init.lua"
  test -d "${TESSERA_JIRA_TEST_HOST_DATA:?Set the existing Neovim data directory}"
  cp -R "$TESSERA_JIRA_TEST_HOST_CONFIG" "$sandbox/config/nvim"
  mkdir -p "$sandbox/data/nvim"
  cp -R "$TESSERA_JIRA_TEST_HOST_DATA/site" "$sandbox/data/nvim/site"
fi
export XDG_CONFIG_HOME="$sandbox/config"
export XDG_DATA_HOME="$sandbox/data"
export XDG_STATE_HOME="$sandbox/state"
export XDG_CACHE_HOME="$sandbox/cache"
export TESSERA_JIRA_TEST_ROOT="$root"
export TESSERA_JIRA_TEST_SANDBOX="$sandbox"
nvim --headless -u NONE -i NONE -n -l "$root/tests/check_composed.lua"
