#!/usr/bin/env bash
# A retired application must stay out of public discovery.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/tests/sandbox.sh"
component_listing="$(bash "$SCRIPT_DIR/install.sh" --list-components)"
startup="$(bash "$SCRIPT_DIR/install.sh" --list-startup-components)"
favorites="$(bash "$SCRIPT_DIR/install.sh" --list-favorite-components)"
grep -q $'^git\t' <<<"$component_listing"
if grep -qi smartgit <<<"$component_listing $startup $favorites"; then
  echo 'Retired component still listed' >&2
  exit 1
fi
