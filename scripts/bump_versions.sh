#!/usr/bin/env bash

# =============================================================================
# Rewrite version strings in tracked files (git 추적 파일의 버전 문자열 수정)
#
# Usage (대상 git 저장소를 작업 디렉터리로 하여 호출):
#   bash .github-common/scripts/bump_versions.sh <이전 버전> <새 버전>
#
# Targets (값이 이전 버전과 같은 것만 변경, 커밋은 하지 않음):
#   - package.xml    : <version>
#   - setup.py       : version=
#   - pyproject.toml : version = ([project], [tool.poetry] 표 안만)
#   - *.pro          : VERSION =
#   - CMakeLists.txt : project(... VERSION ...)
#
# Exit code:
#   - 0 : 성공 (이전 버전이 빈 문자열이면 아무것도 바꾸지 않음)
#   - 1 : 잘못된 인자 개수
# =============================================================================

set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "[ERROR] Usage: bump_versions.sh <previous> <new>" >&2
  exit 1
fi

export PREV="$1" NEW="$2"

if [[ -z "${PREV}" ]]; then
  echo "[WARN] No previous release tag; version files left unchanged"
  exit 0
fi

# 형식별 정규식 : $1 = 앞부분, $2 = 버전 값, $3 = 뒷부분
bump() {
  FILE_RE="$1" perl -0777 -e '
    my $f = shift; open(my $in, "<", $f) or die; local $/; my $s = <$in>; close $in;
    my $re = qr/$ENV{FILE_RE}/;
    if ($s !~ $re) { exit 0 }
    my $v = $2;
    if ($v eq $ENV{PREV}) { $s =~ s/$re/$1$ENV{NEW}$3/; open(my $o, ">", $f) or die; print $o $s; print "U\n" }
    else { print "K:$v\n" }
  ' "$2"
}

while IFS= read -r f; do
  case "${f##*/}" in
    package.xml) re='(<version>\s*)([^<\s]*)(\s*</version>)' ;;
    setup.py) re='(\bversion\s*=\s*["\x27])([^"\x27]*)(["\x27])' ;;
    pyproject.toml) re='(?m)(^\[(?:project|tool\.poetry)\][^\n]*\n(?:(?!\[)[^\n]*\n)*?version\s*=\s*["\x27])([^"\x27]*)(["\x27])' ;;
    *.pro) re='(?m)(^VERSION\s*=\s*)(\S+)()' ;;
    CMakeLists.txt) re='(?s)(project\s*\([^)]*?\bVERSION\s+)([0-9][^\s)]*)()' ;;
    *) continue ;;
  esac
  res="$(bump "${re}" "${f}")"
  case "${res}" in
    U) echo "[INFO] Updated ${f}" ;;
    K:*) echo "[INFO] Kept ${f}: ${res#K:}" ;;
  esac
done < <(git ls-files)
