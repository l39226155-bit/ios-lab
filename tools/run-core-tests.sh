#!/usr/bin/env bash
# Runs inside WSL/Linux: build and test JailbreakCore with the tarball toolchain.
# Every argument goes to `swift test`:
#
#   bash tools/run-core-tests.sh --filter SupportTests
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
. "$dir/assert-tests-ran.sh"

TOOLCHAIN="${SWIFT_TOOLCHAIN:-$HOME/.swift-tc/swift-6.4.3-RELEASE-ubuntu24.04}"
if [ ! -x "$TOOLCHAIN/usr/bin/swift" ]; then
  echo "error: no Swift at $TOOLCHAIN - run tools/fetch-toolchain-deps.sh first" >&2
  exit 1
fi
export PATH="$TOOLCHAIN/usr/bin:$PATH"
# swift-build does not find ICU through its rpath, so the loader needs the
# directory where fetch-toolchain-deps.sh put the missing sonames.
export LD_LIBRARY_PATH="$TOOLCHAIN/usr/lib/swift/linux${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

cd "$dir/../JailbreakCore" || exit 1
swift build || exit 1

output="$(swift test "$@" 2>&1)"
status=$?
printf '%s\n' "$output"
[ "$status" -eq 0 ] || exit "$status"
require_executed_tests "$output" || exit 1
