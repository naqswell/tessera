#!/bin/sh
set -eu
umask 077
root=$(CDPATH= cd -- "${1:?Pass the directory containing the six checkouts}" && pwd -P)
for binary in tessera-review/bin/pln tessera-review/target/debug/tessera-review \
  tessera-jira/access/target/debug/tessera-jira-access \
  tessera-jira/handoff/target/debug/tessera-jira-handoff; do
  test -x "$root/$binary" || { echo "Missing executable: $binary" >&2; exit 1; }
done
for file in tessera-nvim/nvim/.config/nvim/lua/mobile_changes.lua \
  tessera-review/nvim/lua/tessera_review/init.lua tessera-jira/nvim/lua/tessera_jira/init.lua \
  tessera-ui-core/lua/tessera_ui_core/init.lua tessera-nvim-presentation/lua/tessera_nvim_presentation/init.lua \
  tessera-agent/nvim/lua/tessera_agent/init.lua; do
  test -f "$root/$file" || { echo "Missing module: $file" >&2; exit 1; }
done
temp=$(mktemp -d "${TMPDIR:-/tmp}/tessera-mobile.XXXXXXXX")
trap 'rm -rf -- "$temp"' EXIT
export TESSERA_DEMO_ROOT="$root" NVIM_UI=mobile TESSERA_NVIM_REVIEW=none
export HOME="$temp" XDG_CONFIG_HOME="$temp/config" XDG_DATA_HOME="$temp/data"
export XDG_CACHE_HOME="$temp/cache" XDG_STATE_HOME="$temp/state" NVIM_APPNAME=nvim
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$XDG_CONFIG_HOME" "$temp/DEMO"
cp -R "$root/tessera-nvim/nvim/.config/nvim" "$XDG_CONFIG_HOME/nvim"
cd "$temp/DEMO"
git init -q
awk 'BEGIN {for(i=1;i<=80;i++) print "local rate" i " = " i}' > rates.lua
git add rates.lua
git -c user.name=Demo -c user.email=demo@example.invalid -c core.hooksPath=/dev/null commit -qm "Demo baseline"
awk 'BEGIN {for(i=1;i<=80;i++) print "local rate" i " = " (i%8 ? i : 2*i)}' > rates.lua
nvim -i NONE -n --cmd 'lua dofile(vim.env.TESSERA_DEMO_ROOT .. "/tessera-agent/examples/mobile.lua")'
