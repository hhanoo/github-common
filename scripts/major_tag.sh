#!/usr/bin/env bash

# =============================================================================
# Print the major tag (vX) of a stable release tag (vX.Y.Z)
# (정식 릴리즈 태그에서 이동 태그 이름을 출력)
#
# Usage:
#   bash scripts/major_tag.sh <tag>
#
# Exit code:
#   - 0 : vX.Y.Z(숫자만) 형식, vX 출력
#   - 1 : 그 외 형식, 출력 없음
# =============================================================================

set -euo pipefail

if [[ "${1:-}" =~ ^(v[0-9]+)\.[0-9]+\.[0-9]+$ ]]; then
  echo "${BASH_REMATCH[1]}"
else
  exit 1
fi
