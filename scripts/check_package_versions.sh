#!/usr/bin/env bash

# =============================================================================
# Fail when a package.xml version was not bumped since the previous tag
# (이전 태그와 버전이 같은 package.xml이 있으면 실패)
#
# Usage (대상 git 저장소를 작업 디렉터리로 하여 호출):
#   TAG_NAME=<tag> bash .github-common/scripts/check_package_versions.sh
#
# Input:
#   - TAG_NAME environment variable
#
# Exit code:
#   - 0 : 통과 또는 건너뜀 (건너뛰면 "[INFO] Skip ..." 출력)
#   - 1 : 버전이 같은 package.xml 존재
# =============================================================================

set -euo pipefail

# =============================================================================
# 1) Validate input and decide whether to skip
# (입력 검증 및 건너뛸 조건 판단)
# =============================================================================
if [[ -z "${TAG_NAME:-}" ]]; then
  echo "[ERROR] TAG_NAME is not set."
  exit 1
fi

if [[ "${TAG_NAME}" == *-rc* || "${TAG_NAME}" == *-beta* ]]; then
  echo "[INFO] Skip package version check: ${TAG_NAME} is a pre-release"
  exit 0
fi

# 정식 릴리즈 태그만 기준으로 삼는다 (v1 같은 이동 태그와 rc 태그가 기준이 되면 검사가 무력화됨)
PREV_TAG="$(git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' --exclude '*-*' "${TAG_NAME}^" 2> /dev/null || true)"
if [[ -z "${PREV_TAG}" ]]; then
  echo "[INFO] Skip package version check: no previous tag before ${TAG_NAME}"
  exit 0
fi

mapfile -t FILES < <(git ls-files -- '*package.xml')
if [[ ${#FILES[@]} -eq 0 ]]; then
  echo "[INFO] Skip package version check: no package.xml found"
  exit 0
fi

# =============================================================================
# 2) Compare each package.xml version with the previous tag
# (각 package.xml 버전을 이전 태그와 비교)
# =============================================================================
PREV_VERSION="${PREV_TAG#v}"
FAILED=0

for f in "${FILES[@]}"; do
  version="$(sed -n 's|.*<version>\(.*\)</version>.*|\1|p' "${f}" | head -n 1 | xargs)"
  if [[ "${version}" == "${PREV_VERSION}" ]]; then
    echo "[ERROR] ${f} is still ${version} (same as ${PREV_TAG})"
    FAILED=1
  fi
done

if [[ ${FAILED} -eq 1 ]]; then
  echo "[ERROR] Bump the version in the files above before tagging."
  exit 1
fi

echo "[INFO] Package versions differ from ${PREV_TAG}"
