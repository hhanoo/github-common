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
for m in "[feature] Add Z" "[feature] Add A" "[chore] Bump package versions to 1.1.0" "[fix] Fix B" \
         "[chore] Bump C" "[test] Add D" "[build] Pin E" "[merge] Merge F" "Random subject G"; do
  commit "${m}"
  if [[ "${m}" == "[feature] Add A" ]]; then HASH_A="$(git rev-parse HEAD)"; fi
done
git tag v1.1.0
TAG_NAME=v1.1.0 bash "${SCRIPT}" > /dev/null

# shellcheck disable=SC2016
grep -qx 'Changes since `v1.0.0`.' RELEASE_NOTES.md
grep -qx '## Features' RELEASE_NOTES.md && grep -qxE -- '- Add A \(\[[0-9a-f]{7}\]\(https://github\.com/o/r/commit/[0-9a-f]{40}\)\)' RELEASE_NOTES.md
grep -qx '## Maintenance' RELEASE_NOTES.md
grep -qxE -- '- Bump C \(\[[0-9a-f]{7}\]\(https://github\.com/o/r/commit/[0-9a-f]{40}\)\)' RELEASE_NOTES.md
grep -qxE -- '- Add D \(\[[0-9a-f]{7}\]\(https://github\.com/o/r/commit/[0-9a-f]{40}\)\)' RELEASE_NOTES.md
grep -qxE -- '- Pin E \(\[[0-9a-f]{7}\]\(https://github\.com/o/r/commit/[0-9a-f]{40}\)\)' RELEASE_NOTES.md
grep -qxF -- "- Add A ([${HASH_A:0:7}](https://github.com/o/r/commit/${HASH_A}))" RELEASE_NOTES.md
# 커밋 순서 유지 (Z를 먼저 커밋했으므로 알파벳 순이 아니면 Z가 앞)
(( $(grep -n -- '- Add Z' RELEASE_NOTES.md | cut -d: -f1) < $(grep -n -- '- Add A' RELEASE_NOTES.md | cut -d: -f1) ))
absent 'Bump package versions'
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
grep -qxE -- '- Bump C \(\[[0-9a-f]{7}\]\(https://github\.com/o/r/commit/[0-9a-f]{40}\)\)' RELEASE_NOTES.md
grep -qx 'No user-facing changes in this release.' RELEASE_NOTES.md
(( $(grep -n 'No user-facing' RELEASE_NOTES.md | cut -d: -f1) < $(grep -n '^## Maintenance' RELEASE_NOTES.md | cut -d: -f1) ))

echo "PASS: test_release_notes"
