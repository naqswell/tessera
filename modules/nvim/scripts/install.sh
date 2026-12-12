#!/bin/sh
# Stable entry point; the editor installer owns its existing setup workflow.
set -eu
setup_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec bash "$setup_dir/setup-nvim" "$@"
