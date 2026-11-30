#!/usr/bin/env bash
# Syntax-only check of the app sources. Runs inside WSL/Linux with the Swift
# toolchain: `-parse` needs no modules, so SwiftUI/UIKit imports resolve only
# at type-check time on a Mac. This catches syntax errors, nothing more.
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
TOOLCHAIN="${SWIFT_TOOLCHAIN:-$HOME/.swift-tc/swift-6.4.3-RELEASE-ubuntu24.04}"
export LD_LIBRARY_PATH="$TOOLCHAIN/usr/lib/swift/linux${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
FRONTEND="$TOOLCHAIN/usr/bin/swift-frontend"

[ -x "$FRONTEND" ] || { echo "error: no swift-frontend at $FRONTEND" >&2; exit 1; }

cd "$dir/../JailbreakLab" || exit 1
status=0
for file in *.swift; do
  if "$FRONTEND" -parse "$file" 2>&1; then
    echo "  parsed $file"
  else
    echo "  FAILED $file" >&2
    status=1
  fi
done
exit $status
