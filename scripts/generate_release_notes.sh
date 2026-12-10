#!/usr/bin/env bash

# =============================================================================
# Generate RELEASE_NOTES.md from commits between tags
# (태그 범위의 commit을 기반으로 RELEASE_NOTES.md 생성)
# - Entries are listed oldest first, each followed by its short commit hash
# - Version bump commits ("Bump package versions to ...") are skipped
#
# Usage (대상 git 저장소를 작업 디렉터리로 하여 호출):
#   TAG_NAME=<tag> bash .github-common/scripts/generate_release_notes.sh
#
# Input:
#   - TAG_NAME environment variable
#   - GITHUB_SERVER_URL, GITHUB_REPOSITORY environment variables
#
# Output:
#   - RELEASE_NOTES.md (작업 디렉터리)
#
# Supported commit subject formats:
#   - [type] Subject
#   - type: Subject
# =============================================================================

set -euo pipefail

# =============================================================================
# 1) Validate input tag
# (입력 태그 검증)
# =============================================================================
if [[ -z "${TAG_NAME:-}" ]]; then
  echo "[ERROR] TAG_NAME is not set."
  exit 1
fi

# =============================================================================
# 2) Resolve comparison range
# (비교 범위 계산)
# - Find previous tag before current tag
# - If not found, treat as initial release
# =============================================================================
PREV_TAG="$(git describe --tags --abbrev=0 "${TAG_NAME}^" 2>/dev/null || true)"

if [[ -n "${PREV_TAG}" ]]; then
  RANGE="${PREV_TAG}..${TAG_NAME}"
else
  RANGE="${TAG_NAME}"
fi

# =============================================================================
# 3) Collect commits (oldest first)
# (commit 수집, 오래된 것부터)
# - "%H %s": full hash + subject
# =============================================================================
COMMITS="$(git log --reverse "${RANGE}" --pretty=format:'%H %s')"

# =============================================================================
# 4) Initialize temp files
# (섹션별 임시 파일 초기화)
# - mktemp으로 임시 디렉토리를 만들어 작업 디렉토리 오염 방지
# - trap으로 스크립트 종료 시 자동 정리
# =============================================================================
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

for section in breaking hotfix features fixes improvements docs maintenance merge others; do
  : > "${TMP_DIR}/${section}.txt"
done

# =============================================================================
# 5) Normalize and classify commits
# (commit 정규화 및 분류)
# - Entries keep commit order and end with the short hash
# - Skip the release bot's version bump commits
# =============================================================================
while IFS=' ' read -r HASH line; do
  [[ -z "${line}" ]] && continue

  TYPE="others"
  SUBJECT="${line}"

  # Format 1: [type] Subject ([type] 형식)
  if [[ "${line}" =~ ^\[([^\]]+)\][[:space:]]+(.+)$ ]]; then
    TYPE="${BASH_REMATCH[1]}"
    SUBJECT="${BASH_REMATCH[2]}"

  # Format 2: type: Subject (type: 형식)
  elif [[ "${line}" =~ ^([^:]+):[[:space:]]+(.+)$ ]]; then
    TYPE="${BASH_REMATCH[1]}"
    SUBJECT="${BASH_REMATCH[2]}"
  fi

  # Skip version bump commits (버전 올림 commit 제외)
  if [[ "${SUBJECT}" == "Bump package versions to "* ]]; then
    continue
  fi

  # Normalize type text (type 문자열 정규화)
  # - 앞뒤 공백 제거 (bash 내장)
  # - 소문자 변환 (bash 4.0+, GitHub Actions runner 호환)
  TYPE="${TYPE#"${TYPE%%[![:space:]]*}"}"
  TYPE="${TYPE%"${TYPE##*[![:space:]]}"}"
  TYPE="${TYPE,,}"

  case "${TYPE}" in
    "!breaking change"|breaking) SECTION="breaking" ;;
    "!hotfix"|hotfix) SECTION="hotfix" ;;
    feature|feat) SECTION="features" ;;
    fix) SECTION="fixes" ;;
    perf|refactor|cleanup) SECTION="improvements" ;;
    docs|doc) SECTION="docs" ;;
    build|design|style|comment|test|tests|chore|rename|remove|setting|settings) SECTION="maintenance" ;;
    merge) SECTION="merge" ;;
    *) SECTION="others" ;;
  esac
  echo "- ${SUBJECT} ([${HASH:0:7}](${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/commit/${HASH}))" >> "${TMP_DIR}/${SECTION}.txt"
done <<< "${COMMITS}"

# =============================================================================
# 6) Build RELEASE_NOTES.md
# (간결한 공개용 릴리즈 노트 생성)
# - Expose only major sections, each in commit order (oldest first)
# - Perf/refactor/cleanup are grouped into Improvements
# - Hide internal/noisy sections (merge, others) from public release notes
# - Print the "no user-facing changes" line before the sections
# =============================================================================
{
  if [[ -n "${PREV_TAG}" ]]; then
    echo "Changes since \`${PREV_TAG}\`."
  else
    echo "Initial release."
  fi
  echo

  # --- Fallback: 공개 섹션이 하나도 없을 때 ---
  if [[ ! -s "${TMP_DIR}/breaking.txt" && ! -s "${TMP_DIR}/hotfix.txt" && \
        ! -s "${TMP_DIR}/features.txt" && ! -s "${TMP_DIR}/fixes.txt" && \
        ! -s "${TMP_DIR}/improvements.txt" && ! -s "${TMP_DIR}/docs.txt" ]]; then
    echo "No user-facing changes in this release."
    echo
  fi

  # --- Sections (섹션 출력) ---
  print_section() {
    if [[ -s "${TMP_DIR}/$2.txt" ]]; then
      echo "## $1"
      cat "${TMP_DIR}/$2.txt"
      echo
    fi
  }
  print_section "Breaking Changes" breaking
  print_section "Hotfix" hotfix
  print_section "Features" features
  print_section "Fixes" fixes
  print_section "Improvements" improvements
  print_section "Documentation" docs
  print_section "Maintenance" maintenance

  if [[ -n "${PREV_TAG}" ]]; then
    echo "---"
    echo "**Full Changelog**: ${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/compare/${PREV_TAG}...${TAG_NAME}"
  fi
} > RELEASE_NOTES.md

# =============================================================================
# 7) Print generated notes
# (생성 결과 로그 출력)
# =============================================================================
OTHERS_COUNT="$(wc -l < "${TMP_DIR}/others.txt")"
if [[ "${OTHERS_COUNT}" -gt 0 ]]; then
  echo "[INFO] ${OTHERS_COUNT} commit(s) not classified (others)."
fi

echo "========== RELEASE_NOTES.md =========="
cat RELEASE_NOTES.md
echo "====================================="