#!/bin/sh
set -eu
umask 077
root=$(CDPATH= cd -- "$(dirname "$0")/../../.." && pwd -P)
for binary in modules/review/bin/pln modules/review/target/debug/tessera-review \
  modules/jira/access/target/debug/tessera-jira-access \
  modules/jira/handoff/target/debug/tessera-jira-handoff; do
  test -x "$root/$binary" || { echo "Missing executable: $binary" >&2; exit 1; }
done
for file in modules/nvim/nvim/.config/nvim/lua/mobile_changes.lua \
  modules/review/nvim/lua/tessera_review/init.lua modules/jira/nvim/lua/tessera_jira/init.lua \
  shared/ui-core/lua/tessera_ui_core/init.lua shared/nvim-presentation/lua/tessera_nvim_presentation/init.lua \
  modules/agent/nvim/lua/tessera_agent/init.lua; do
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
cp -R "$root/modules/nvim/nvim/.config/nvim" "$XDG_CONFIG_HOME/nvim"
cd "$temp/DEMO"
git init -q
awk 'BEGIN {for(i=1;i<=80;i++) print "local rate" i " = " i}' > rates.lua
git add rates.lua
git -c user.name=Demo -c user.email=demo@example.invalid -c core.hooksPath=/dev/null commit -qm "Demo baseline"
awk 'BEGIN {for(i=1;i<=80;i++) print "local rate" i " = " (i%8 ? i : 2*i)}' > rates.lua
nvim -i NONE -n --cmd 'lua dofile(vim.env.TESSERA_DEMO_ROOT .. "/modules/agent/examples/mobile.lua")'
