#!/usr/bin/env bash

# =============================================================================
# Compute the next release version from the last stable tag
# (마지막 정식 태그를 기준으로 다음 릴리즈 버전 계산)
#
# Usage (대상 git 저장소를 작업 디렉터리로 하여 호출):
#   bash .github-common/scripts/next_version.sh <patch|minor|major|X.Y.Z>
#
# Output (stdout):
#   - 1st line : new version X.Y.Z
#   - 2nd line : previous version X.Y.Z (정식 태그가 없으면 빈 줄)
#
# Exit code:
#   - 0 : 성공
#   - 1 : 잘못된 입력, 이전 버전 이하, 이미 존재하는 태그
# =============================================================================

set -euo pipefail

INPUT="${1:-}"

# 정식 릴리즈 태그만 기준으로 삼는다 (v1 같은 이동 태그와 rc 태그 제외)
PREV_TAG="$(git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' --exclude '*-*' HEAD 2> /dev/null || true)"
PREV="${PREV_TAG#v}"

if [[ "${INPUT}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  NEW="${INPUT}"
  if [[ -n "${PREV}" ]]; then
    if [[ "${NEW}" == "${PREV}" || "$(printf '%s\n%s\n' "${PREV}" "${NEW}" | sort -V | tail -n1)" != "${NEW}" ]]; then
      echo "[ERROR] ${NEW} is not greater than ${PREV}" >&2
      exit 1
    fi
  fi
elif [[ "${INPUT}" =~ ^(patch|minor|major)$ ]]; then
  IFS=. read -r MAJOR MINOR PATCH <<< "${PREV:-0.0.0}"
  case "${INPUT}" in
    major) NEW="$((MAJOR + 1)).0.0" ;;
    minor) NEW="${MAJOR}.$((MINOR + 1)).0" ;;
    patch) NEW="${MAJOR}.${MINOR}.$((PATCH + 1))" ;;
  esac
else
  echo "[ERROR] Invalid input '${INPUT}': use patch, minor, major or X.Y.Z" >&2
  exit 1
fi

if git rev-parse -q --verify "refs/tags/v${NEW}" > /dev/null; then
  echo "[ERROR] Tag v${NEW} already exists" >&2
  exit 1
fi

printf '%s\n%s\n' "${NEW}" "${PREV}"
