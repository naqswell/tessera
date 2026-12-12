#!/bin/sh
set -eu
umask 077
plugin=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
: "${TESSERA_UI_CORE:?Set TESSERA_UI_CORE to the explicitly selected Tessera UI Core checkout}"
test -f "$TESSERA_UI_CORE/lua/tessera_ui_core/init.lua" || {
  echo "TESSERA_UI_CORE must contain lua/tessera_ui_core/init.lua" >&2
  exit 1
}
export TESSERA_UI_CORE
export LUA_PATH="$TESSERA_UI_CORE/lua/?.lua;$TESSERA_UI_CORE/lua/?/init.lua;;"
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/tessera-jira-nvim.XXXXXX")
trap 'rm -rf "$sandbox"' EXIT HUP INT TERM
export TESSERA_JIRA_TEST_PLUGIN="$plugin"
export TESSERA_JIRA_TEST_SANDBOX="$sandbox"
export XDG_CONFIG_HOME="$sandbox/config"
export XDG_DATA_HOME="$sandbox/data"
export XDG_STATE_HOME="$sandbox/state"
export XDG_CACHE_HOME="$sandbox/cache"
if [ -n "${TESSERA_PRESENTATION:-}" ]; then
  test -f "$TESSERA_PRESENTATION/lua/tessera_nvim_presentation/init.lua" || {
    echo "TESSERA_PRESENTATION must contain lua/tessera_nvim_presentation/init.lua" >&2
    exit 1
  }
  TESSERA_TEST_PRESENTATION=$TESSERA_PRESENTATION
  export TESSERA_TEST_PRESENTATION
fi
if [ "$#" -eq 0 ]; then
  set -- headless draft delivery reader_ui mobile_ui pointer_ui registration reader_store core_dependency
  if [ -n "${TESSERA_TEST_PRESENTATION:-}" ]; then set -- "$@" presentation_dependency; fi
fi
for test in "$@"; do
  nvim --headless -u NONE -i NONE \
    --cmd 'lua vim.opt.runtimepath:prepend(vim.env.TESSERA_UI_CORE)' \
    --cmd 'lua if vim.env.TESSERA_TEST_PRESENTATION then vim.opt.runtimepath:prepend(vim.env.TESSERA_TEST_PRESENTATION) end' \
    -l "$plugin/tests/$test.lua"
done
