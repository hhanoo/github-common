#!/usr/bin/env bash

# =============================================================================
# scripts/bump_versions.sh 시험
# (임시 git 저장소에서 파일 내용과 출력을 검사)
# =============================================================================

set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/bump_versions.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

OUT=""
RC=0

# 임시 저장소 생성 후 이동
new_repo() { mkdir "${WORK}/$1" && cd "${WORK}/$1" && git init -q; }
commit() { git add -A && git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m "$1"; }
# put <경로> <내용> : 디렉터리를 만들며 파일 작성
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
run() { RC=0; OUT=$(bash "${SCRIPT}" "$@" 2>&1) || RC=$?; }
expect_rc() { [[ ${RC} -eq $1 ]] || { echo "FAIL: rc=${RC}, want $1"; echo "${OUT}"; exit 1; }; }
expect_out() { grep -qF -- "$1" <<< "${OUT}" || { echo "FAIL: output lacks '$1'"; echo "${OUT}"; exit 1; }; }
# expect_file <경로> <내용> : 파일 전체가 내용과 같은지 확인
expect_file() { [[ "$(cat "$1")" == "$2" ]] || { echo "FAIL: $1 is:"; cat "$1"; exit 1; }; }

PKG='<package format="3">
  <version>  %s  </version>
</package>'

test_package_xml() {
  new_repo pkg
  # shellcheck disable=SC2059
  put a/package.xml "$(printf "${PKG}" 1.2.3)"; commit one
  run 1.2.3 1.2.4; expect_rc 0
  # shellcheck disable=SC2059
  expect_file a/package.xml "$(printf "${PKG}" 1.2.4)"
}

test_setup_py() {
  new_repo setup
  put a/setup.py 'setup(name="a", version="1.2.3", x=1)'
  put b/setup.py "setup(name='b', version='1.2.3')"; commit one
  run 1.2.3 1.2.4; expect_rc 0
  expect_file a/setup.py 'setup(name="a", version="1.2.4", x=1)'
  expect_file b/setup.py "setup(name='b', version='1.2.4')"
}

test_pyproject() {
  new_repo pyproj
  put pyproject.toml $'[project]\nname = "p"\nversion = "1.2.3"'; commit one
  run 1.2.3 1.2.4; expect_rc 0
  expect_file pyproject.toml $'[project]\nname = "p"\nversion = "1.2.4"'
}

test_pyproject_only_project_table() {
  new_repo pyprojtable
  put pyproject.toml $'[tool.poetry.dependencies.foo]\nversion = "1.2.3"\n\n[project]\nname = "p"\nversion = "1.2.3"\n\n[tool.x]\nversion = "1.2.3"'; commit one
  run 1.2.3 1.2.4; expect_rc 0
  expect_file pyproject.toml $'[tool.poetry.dependencies.foo]\nversion = "1.2.3"\n\n[project]\nname = "p"\nversion = "1.2.4"\n\n[tool.x]\nversion = "1.2.3"'
}

test_qt_pro() {
  new_repo qt
  put x/x.pro $'QT += core\nVERSION = 1.2.3'; commit one
  run 1.2.3 1.2.4; expect_rc 0
  expect_file x/x.pro $'QT += core\nVERSION = 1.2.4'
}

test_cmake() {
  new_repo cmake
  put CMakeLists.txt $'cmake_minimum_required(VERSION 3.10)\nproject(foo VERSION 1.2.3 LANGUAGES CXX)'; commit one
  run 1.2.3 1.2.4; expect_rc 0
  expect_file CMakeLists.txt $'cmake_minimum_required(VERSION 3.10)\nproject(foo VERSION 1.2.4 LANGUAGES CXX)'
}

test_keeps_other_versions() {
  new_repo keep
  put sub/package.xml '<version>1.1.0</version>'
  put third/setup.py "setup(version='0.1')"; commit one
  run 1.2.3 1.2.4; expect_rc 0
  expect_file sub/package.xml '<version>1.1.0</version>'
  expect_file third/setup.py "setup(version='0.1')"
  expect_out "[INFO] Kept sub/package.xml: 1.1.0"
  expect_out "[INFO] Kept third/setup.py: 0.1"
}

test_ignores_untracked() {
  new_repo untracked
  commit one
  put src/vision/x/package.xml '<version>1.2.3</version>'
  run 1.2.3 1.2.4; expect_rc 0
  expect_file src/vision/x/package.xml '<version>1.2.3</version>'
}

test_reports_changed_files() {
  new_repo report
  put a/package.xml '<version>1.2.3</version>'
  put CMakeLists.txt 'project(foo VERSION 1.2.3)'; commit one
  run 1.2.3 1.2.4; expect_rc 0
  expect_out "[INFO] Updated a/package.xml"
  expect_out "[INFO] Updated CMakeLists.txt"
}

test_no_previous_version() {
  new_repo noprev
  put a/package.xml '<version>1.2.3</version>'; commit one
  run "" 0.0.1; expect_rc 0
  expect_file a/package.xml '<version>1.2.3</version>'
  expect_out "[WARN] No previous release tag; version files left unchanged"
}

test_no_version_files() {
  new_repo none
  commit one
  run 1.2.3 1.2.4; expect_rc 0
  ! grep -qF Updated <<< "${OUT}" || { echo "FAIL: unexpected Updated"; exit 1; }
}

test_wrong_arg_count() {
  new_repo args
  run 1.2.3; expect_rc 1; expect_out "[ERROR]"
}

for t in test_package_xml test_setup_py test_pyproject test_pyproject_only_project_table test_qt_pro test_cmake \
         test_keeps_other_versions test_ignores_untracked test_reports_changed_files \
         test_no_previous_version test_no_version_files test_wrong_arg_count; do
  ( "${t}" ) || { echo "FAIL: ${t}"; exit 1; }
  echo "ok ${t}"
done

echo "PASS: test_bump_versions"
