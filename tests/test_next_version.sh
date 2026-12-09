#!/usr/bin/env bash

# =============================================================================
# scripts/next_version.sh 시험
# (임시 git 저장소에서 종료 코드와 출력을 검사)
# =============================================================================

set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/next_version.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

OUT=""
RC=0

# 임시 저장소 생성 후 이동
new_repo() { mkdir "${WORK}/$1" && cd "${WORK}/$1" && git init -q; }
commit() { git add -A && git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m "$1"; }
run() { RC=0; OUT=$(bash "${SCRIPT}" "$1" 2>&1) || RC=$?; }
expect_rc() { [[ ${RC} -eq $1 ]] || { echo "FAIL: rc=${RC}, want $1"; echo "${OUT}"; exit 1; }; }
expect_out() { grep -qF -- "$1" <<< "${OUT}" || { echo "FAIL: output lacks '$1'"; echo "${OUT}"; exit 1; }; }
# 표준 출력 전체가 기대값과 같은지 검사 (줄바꿈은 \n으로 표기)
expect_exact() { [[ "${OUT}" == "$1" ]] || { echo "FAIL: output is '${OUT}', want '$1'"; exit 1; }; }

test_patch() {
  new_repo patch; commit one; git tag v1.2.3
  run patch; expect_rc 0; expect_exact $'1.2.4\n1.2.3'
}

test_minor() {
  new_repo minor; commit one; git tag v1.2.3
  run minor; expect_rc 0; expect_exact $'1.3.0\n1.2.3'
}

test_major() {
  new_repo major; commit one; git tag v1.2.3
  run major; expect_rc 0; expect_exact $'2.0.0\n1.2.3'
}

test_ignores_prerelease_and_moving_tags() {
  new_repo ignores; commit one; git tag v1.2.3
  commit two; git tag v1.3.0-rc1; git tag v1
  run patch; expect_rc 0; expect_exact $'1.2.4\n1.2.3'
}

test_no_previous_tag() {
  new_repo notag; commit one
  run patch; expect_rc 0; expect_exact "0.0.1"
  # 둘째 줄(이전 버전)이 빈 줄로 출력되는지 확인 ($(...)가 끝 줄바꿈을 지우므로 줄 수로 검사)
  [[ $(bash "${SCRIPT}" patch | wc -l) -eq 2 ]] || { echo "FAIL: expected 2 lines"; exit 1; }
}

test_explicit_version() {
  new_repo explicit; commit one; git tag v1.2.3
  run 1.5.0; expect_rc 0; expect_exact $'1.5.0\n1.2.3'
}

test_explicit_not_greater() {
  new_repo notgreater; commit one; git tag v1.2.3
  run 1.2.3; expect_rc 1; expect_out "[ERROR] 1.2.3 is not greater than 1.2.3"
}

test_explicit_tag_exists() {
  new_repo exists; commit one; git tag v1.2.3
  git checkout -q -b other; commit two; git tag v1.5.0; git checkout -q -
  run 1.5.0; expect_rc 1; expect_out "[ERROR] Tag v1.5.0 already exists"
}

test_invalid_input() {
  new_repo invalid; commit one; git tag v1.2.3
  local bad
  for bad in v1.5.0 1.5 foo; do
    run "${bad}"; expect_rc 1; expect_out "[ERROR] Invalid input"
  done
}

for t in test_patch test_minor test_major test_ignores_prerelease_and_moving_tags \
         test_no_previous_tag test_explicit_version test_explicit_not_greater \
         test_explicit_tag_exists test_invalid_input; do
  ( "${t}" ) || { echo "FAIL: ${t}"; exit 1; }
  echo "ok ${t}"
done

echo "PASS: test_next_version"
