#!/usr/bin/env bash

# =============================================================================
# scripts/generate_release_notes.sh 시험
# (임시 git 저장소에서 RELEASE_NOTES.md 내용을 검사)
# =============================================================================

set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/generate_release_notes.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

export GITHUB_SERVER_URL="https://github.com" GITHUB_REPOSITORY="o/r"

absent() { ! grep -q "$1" RELEASE_NOTES.md || { echo "FAIL: unexpected '$1'"; exit 1; }; }
commit() { git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m "$1"; }

# =============================================================================
# 1) 공개 절과 Maintenance 절이 섞인 릴리즈
# =============================================================================
mkdir "${WORK}/a" && cd "${WORK}/a"
git init -q
commit "[feature] Old feature"
git tag v1.0.0
for m in "[feature] Add A" "[fix] Fix B" "[chore] Bump C" "[test] Add D" "[build] Pin E" \
         "[merge] Merge F" "Random subject G"; do
  commit "${m}"
done
git tag v1.1.0
TAG_NAME=v1.1.0 bash "${SCRIPT}" > /dev/null

# shellcheck disable=SC2016
grep -qx 'Changes since `v1.0.0`.' RELEASE_NOTES.md
grep -qx '## Features' RELEASE_NOTES.md && grep -qx -- '- Add A' RELEASE_NOTES.md
grep -qx '## Maintenance' RELEASE_NOTES.md
grep -qx -- '- Bump C' RELEASE_NOTES.md
grep -qx -- '- Add D' RELEASE_NOTES.md
grep -qx -- '- Pin E' RELEASE_NOTES.md
absent 'Merge F'
absent 'Random subject G'
absent 'Old feature'
[[ $(grep -n '## Documentation\|## Maintenance\|Full Changelog' RELEASE_NOTES.md | cut -d: -f2 | tr '\n' '|') == *'## Maintenance|**Full Changelog**'* ]]

# =============================================================================
# 2) chore만 있는 릴리즈
# =============================================================================
mkdir "${WORK}/b" && cd "${WORK}/b"
git init -q
commit "[feature] Old feature"
git tag v1.0.0
commit "[chore] Bump C"
git tag v1.0.1
TAG_NAME=v1.0.1 bash "${SCRIPT}" > /dev/null

grep -qx '## Maintenance' RELEASE_NOTES.md
grep -qx -- '- Bump C' RELEASE_NOTES.md
grep -qx 'No user-facing changes in this release.' RELEASE_NOTES.md

echo "PASS: test_release_notes"
