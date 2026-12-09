#!/usr/bin/env bash

# =============================================================================
# scripts/check_package_versions.sh 시험
# (임시 git 저장소에서 종료 코드와 출력을 검사)
# =============================================================================

set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/check_package_versions.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

OUT=""
RC=0

# 임시 저장소 생성 후 이동
new_repo() { mkdir "${WORK}/$1" && cd "${WORK}/$1" && git init -q; }
commit() { git add -A && git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m "$1"; }
# pkg <경로> <버전> : 태그 앞뒤에 공백이 있는 견본 작성
pkg() {
  mkdir -p "$(dirname "$1")"
  printf '<?xml version="1.0"?>\n<package format="3">\n  <name>x</name>\n  <version>  %s  </version>\n</package>\n' "$2" > "$1"
}
run() { RC=0; OUT=$(TAG_NAME="$1" bash "${SCRIPT}" 2>&1) || RC=$?; }
expect_rc() { [[ ${RC} -eq $1 ]] || { echo "FAIL: rc=${RC}, want $1"; echo "${OUT}"; exit 1; }; }
expect_out() { grep -qF -- "$1" <<< "${OUT}" || { echo "FAIL: output lacks '$1'"; echo "${OUT}"; exit 1; }; }

test_pass_when_bumped() {
  new_repo bumped
  pkg pkg_a/package.xml 1.0.0; pkg pkg_b/package.xml 1.0.0; commit one; git tag v1.0.0
  pkg pkg_a/package.xml 1.1.0; pkg pkg_b/package.xml 1.1.0; commit two; git tag v1.1.0
  run v1.1.0; expect_rc 0
}

test_fail_when_not_bumped() {
  new_repo notbumped
  pkg pkg_a/package.xml 1.0.0; pkg pkg_b/package.xml 1.0.0; commit one; git tag v1.0.0
  pkg pkg_a/package.xml 1.1.0; commit two; git tag v1.1.0
  run v1.1.0; expect_rc 1
  expect_out "[ERROR] pkg_b/package.xml is still 1.0.0 (same as v1.0.0)"
  expect_out "[ERROR] Bump the version in the files above before tagging."
}

test_external_package_passes() {
  new_repo external
  pkg pkg_a/package.xml 1.0.0; pkg pkg_b/package.xml 0.3.2; commit one; git tag v1.0.0
  pkg pkg_a/package.xml 1.1.0; commit two; git tag v1.1.0
  run v1.1.0; expect_rc 0
}

test_skip_no_previous_tag() {
  new_repo firsttag
  pkg pkg_a/package.xml 1.0.0; commit one; git tag v1.0.0
  run v1.0.0; expect_rc 0; expect_out "[INFO] Skip"
}

test_skip_prerelease() {
  new_repo prerelease
  pkg pkg_a/package.xml 1.0.0; commit one; git tag v1.0.0
  commit two; git tag v1.1.0-rc1
  run v1.1.0-rc1; expect_rc 0; expect_out "[INFO] Skip"
}

test_skip_no_package_xml() {
  new_repo nopkg
  commit one; git tag v1.0.0
  commit two; git tag v1.1.0
  run v1.1.0; expect_rc 0; expect_out "[INFO] Skip"
}

test_ignores_untracked() {
  new_repo untracked
  pkg pkg_a/package.xml 1.0.0; commit one; git tag v1.0.0
  pkg pkg_a/package.xml 1.1.0; commit two; git tag v1.1.0
  pkg .github-common/x/package.xml 1.0.0
  run v1.1.0; expect_rc 0
}

test_ignores_moving_major_tag() {
  new_repo moving
  pkg pkg_a/package.xml 1.0.0; pkg pkg_b/package.xml 1.0.0; commit one; git tag v1.0.0; git tag -a v1 -m v1
  pkg pkg_a/package.xml 1.1.0; commit two; git tag v1.1.0
  run v1.1.0; expect_rc 1; expect_out "pkg_b/package.xml"
}

test_compares_with_last_stable_release() {
  new_repo stable
  pkg pkg_a/package.xml 1.0.0; commit one; git tag v1.0.0
  commit two; git tag v1.1.0-rc1
  commit three; git tag v1.1.0
  run v1.1.0; expect_rc 1; expect_out "same as v1.0.0"
}

for t in test_pass_when_bumped test_fail_when_not_bumped test_external_package_passes \
         test_skip_no_previous_tag test_skip_prerelease test_skip_no_package_xml \
         test_ignores_untracked \
         test_ignores_moving_major_tag test_compares_with_last_stable_release; do
  ( "${t}" ) || { echo "FAIL: ${t}"; exit 1; }
  echo "ok ${t}"
done

echo "PASS: test_check_package_versions"
