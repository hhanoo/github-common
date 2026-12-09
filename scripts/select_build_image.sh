#!/usr/bin/env bash

# =============================================================================
# Select the image used to verify the build before a release
# (릴리즈 전 빌드 검증에 쓸 이미지 선택: skip / pull / build)
#
# Usage (대상 git 저장소를 작업 디렉터리로 하여 호출):
#   bash .github-common/scripts/select_build_image.sh <owner/repo> <image-list.json>
#
# Output (stdout, $GITHUB_OUTPUT 형식):
#   - mode=<skip|pull|build>
#   - image=<이미지> (skip이면 빈 값)
#   선택 이유는 [INFO] 한 줄로 stderr에 남긴다.
#
# Exit code:
#   - 0 : 성공
# =============================================================================

set -euo pipefail

REPO="${1:?usage: select_build_image.sh <owner/repo> <image-list.json>}"
LIST="${2:?usage: select_build_image.sh <owner/repo> <image-list.json>}"

emit() {
  echo "[INFO] $3" >&2
  printf 'mode=%s\nimage=%s\n' "$1" "$2"
  exit 0
}

if [[ ! -f docker/commands.sh ]] || ! grep -q '^build()' docker/commands.sh; then
  emit skip "" "docker/commands.sh has no build(): skipping build verification"
fi

ENTRY="$(jq -c --arg r "${REPO}" '[.[] | select(.source_repo == $r)] | first // empty' "${LIST}")"
if [[ -n "${ENTRY}" ]]; then
  REF="$(jq -r '.source_ref // empty' <<< "${ENTRY}")"
  if [[ -n "${REF}" ]] && git rev-parse -q --verify "${REF}^{commit}" > /dev/null \
    && git diff --quiet "${REF}" HEAD -- docker/; then
    IMAGE="$(jq -r '"\(.repo):\(.tag)"' <<< "${ENTRY}")"
    emit pull "${IMAGE}" "docker/ unchanged since ${REF}: pulling ${IMAGE}"
  fi
fi

emit build "local/release-verify:latest" "no reusable published image: building from docker/Dockerfile"
