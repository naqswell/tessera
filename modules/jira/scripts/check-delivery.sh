#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
export TESSERA_JIRA_TEST_HANDOFF=1
export TESSERA_JIRA_TEST_DELIVERY=1
exec sh "$root/scripts/check-composed.sh"
