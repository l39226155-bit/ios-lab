#!/usr/bin/env bash
# Run the JailbreakCore tests with whatever Swift toolchain is reachable:
#
#   ./test-core.sh                          all tests
#   ./test-core.sh --filter SupportTests    one suite (args go to `swift test`)
#
# Exits non-zero when no test was executed, unlike `swift test` itself.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/tools/assert-tests-ran.sh"

if command -v swift >/dev/null 2>&1; then
  cd "$here/JailbreakCore"
  status=0
  output="$(swift test "$@" 2>&1)" || status=$?
  printf '%s\n' "$output"
  [ "$status" -eq 0 ] || exit "$status"
  require_executed_tests "$output" || exit 1
  exit 0
fi

if command -v wsl.exe >/dev/null 2>&1; then
  # WSL needs /mnt/<drive>/..., so translate the Windows path we started in.
  wsl_dir="$(cd "$here" && pwd -W | sed 's|^\([A-Za-z]\):|/mnt/\L\1|')"
  # MSYS2_ARG_CONV_EXCL stops Git Bash from rewriting the WSL-side path.
  MSYS2_ARG_CONV_EXCL='*' wsl.exe -d Ubuntu -- bash "$wsl_dir/tools/run-core-tests.sh" "$@" 2>&1 | tr -d '\000'
  exit "${PIPESTATUS[0]}"
fi

echo "error: no Swift and no WSL here; run 'swift test' inside JailbreakCore yourself." >&2
exit 1
