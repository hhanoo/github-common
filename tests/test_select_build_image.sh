#!/usr/bin/env bash

# =============================================================================
# scripts/select_build_image.sh 시험
# (임시 git 저장소와 이미지 목록 JSON으로 mode, image 출력을 검사)
# =============================================================================

set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/scripts/select_build_image.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

OUT=""
RC=0

# 임시 저장소 생성 후 이동
new_repo() { mkdir "${WORK}/$1" && cd "${WORK}/$1" && git init -q; }
commit() { git add -A && git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m "$1"; }
# 이미지 목록 JSON 작성: list <source_repo> <source_ref>
list() {
  printf '[{"tag":"x-humble","repo":"hhanoo/project","path":"docker","source_repo":"%s","source_ref":"%s"},{"tag":"y","repo":"hhanoo/project","path":"docker"}]' "$1" "$2" > "${WORK}/list.json"
}
run() { RC=0; OUT=$(bash "${SCRIPT}" hhanoo/x "${WORK}/list.json" 2> /dev/null) || RC=$?; }
expect_rc() { [[ ${RC} -eq $1 ]] || { echo "FAIL: rc=${RC}, want $1"; echo "${OUT}"; exit 1; }; }
expect_exact() { [[ "${OUT}" == "$1" ]] || { echo "FAIL: output is '${OUT}', want '$1'"; exit 1; }; }
# docker/commands.sh에 build()가 있는 저장소를 만들고 v1.0.0 태그
docker_repo() {
  new_repo "$1"; mkdir docker; echo 'build() { :; }' > docker/commands.sh; commit one; git tag v1.0.0
}

test_skip_without_commands() {
  new_repo nocmd; commit one; list hhanoo/x v1.0.0
  run; expect_rc 0; expect_exact $'mode=skip\nimage='
}

test_skip_without_build_function() {
  new_repo nobuild; mkdir docker; echo 'run() { :; }' > docker/commands.sh; commit one
  list hhanoo/x v1.0.0
  run; expect_rc 0; expect_exact $'mode=skip\nimage='
}

test_pull_when_docker_unchanged() {
  docker_repo pull; mkdir src; echo a > src/a; commit two; list hhanoo/x v1.0.0
  run; expect_rc 0; expect_exact $'mode=pull\nimage=hhanoo/project:x-humble'
}

test_build_when_docker_changed() {
  docker_repo changed; echo FROM x > docker/Dockerfile; commit two; list hhanoo/x v1.0.0
  run; expect_rc 0; expect_exact $'mode=build\nimage=local/release-verify:latest'
}

test_build_when_not_listed() {
  docker_repo notlisted; list hhanoo/other v1.0.0
  run; expect_rc 0; expect_exact $'mode=build\nimage=local/release-verify:latest'
}

test_build_when_ref_missing() {
  docker_repo refmissing; list hhanoo/x v9.9.9
  run; expect_rc 0; expect_exact $'mode=build\nimage=local/release-verify:latest'
}

for t in test_skip_without_commands test_skip_without_build_function \
         test_pull_when_docker_unchanged test_build_when_docker_changed \
         test_build_when_not_listed test_build_when_ref_missing; do
  ( "${t}" ) || { echo "FAIL: ${t}"; exit 1; }
  echo "ok ${t}"
done

echo "PASS: test_select_build_image"
