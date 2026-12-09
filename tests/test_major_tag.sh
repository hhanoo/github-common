#!/usr/bin/env bash

# =============================================================================
# scripts/major_tag.sh 시험
# =============================================================================

set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/major_tag.sh"

[[ $(bash "${SCRIPT}" v1.0.0) == v1 ]]
[[ $(bash "${SCRIPT}" v2.13.4) == v2 ]]
reject() { if bash "${SCRIPT}" "$1"; then echo "FAIL: accepted $1"; exit 1; fi; }
# test_move_tag_rejects_prerelease
reject v1.1.0-rc1
reject v1
reject 1.0.0
echo "OK: major_tag"
