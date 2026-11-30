#!/usr/bin/env bash
# Build JailbreakLab and turn it into an .ipa.
#
#   ./build-ipa.sh              build an unsigned .ipa (needs macOS + Xcode)
#   ./build-ipa.sh --ldid      same, then sign the binary with ldid for a
#                               device that already ignores code signatures
#   ./build-ipa.sh --selftest  run anywhere: pack a stub bundle and verify the
#                               archive layout without compiling anything
set -euo pipefail
cd "$(dirname "$0")"

# `command -v python3` can point at the Microsoft Store stub that exits 49,
# so every candidate has to prove it actually runs.
find_python() {
  local candidate
  for candidate in python3 python; do
    command -v "$candidate" >/dev/null 2>&1 || continue
    if "$candidate" -c 'import sys; raise SystemExit(0)' >/dev/null 2>&1; then
      printf '%s' "$candidate"
      return 0
    fi
  done
  return 1
}

PY="${PYTHON:-$(find_python)}"
[[ -n "$PY" ]] || { echo "error: no working python3/python found" >&2; exit 1; }
echo "using $PY ($($PY -c 'import sys; print(sys.version.split()[0])'))"

APP_NAME="JailbreakLab"
OUT="build/${APP_NAME}.ipa"

selftest() {
  rm -rf build/selftest
  mkdir -p "build/selftest/${APP_NAME}.app"
  cp "${APP_NAME}/Info.plist" "build/selftest/${APP_NAME}.app/Info.plist"

  # Minimal arm64 Mach-O placeholder: the packer only needs the file that
  # CFBundleExecutable names, so a header is enough to test the archive.
  printf '\xcf\xfa\xed\xfe\x0c\x00\x00\x01' > "build/selftest/${APP_NAME}.app/${APP_NAME}"
  head -c 512 /dev/zero >> "build/selftest/${APP_NAME}.app/${APP_NAME}"
  chmod +x "build/selftest/${APP_NAME}.app/${APP_NAME}"

  "$PY" tools/pack_ipa.py pack "build/selftest/${APP_NAME}.app" "build/${APP_NAME}-selftest.ipa"
  "$PY" tools/pack_ipa.py verify "build/${APP_NAME}-selftest.ipa"
  echo "selftest: OK (packaging and verification path works)"
}

build() {
  local signing="${1:-unsigned}"

  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "error: an .app can only be compiled on macOS - run this script there." >&2
    echo "       for the packaging check on this machine: ./build-ipa.sh --selftest" >&2
    exit 1
  fi
  command -v xcodebuild >/dev/null 2>&1 || { echo "error: xcodebuild not found (install Xcode)" >&2; exit 1; }

  if [[ ! -d "${APP_NAME}.xcodeproj" ]]; then
    command -v xcodegen >/dev/null 2>&1 || { echo "error: install xcodegen (brew install xcodegen)" >&2; exit 1; }
    xcodegen generate
  fi

  xcodebuild \
    -project "${APP_NAME}.xcodeproj" \
    -scheme "${APP_NAME}" \
    -sdk iphoneos \
    -configuration Release \
    -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO \
    build

  local app="build/Build/Products/Release-iphoneos/${APP_NAME}.app"
  [[ -d "$app" ]] || { echo "error: expected $app after build" >&2; exit 1; }

  if [[ "$signing" == "ldid" ]]; then
    command -v ldid >/dev/null 2>&1 || { echo "error: ldid not found (apt install ldid2 / brew install ldid)" >&2; exit 1; }
    ldid -S"${APP_NAME}/${APP_NAME}.entitlements" "$app/${APP_NAME}"
    echo "signed with ldid using ${APP_NAME}.entitlements"
    echo "note: this only installs on a device that already ignores signatures"
  fi

  "$PY" tools/pack_ipa.py pack "$app" "$OUT"
  "$PY" tools/pack_ipa.py verify "$OUT"
}

case "${1:-}" in
  --selftest) selftest ;;
  --ldid)     build ldid ;;
  "")         build unsigned ;;
  -h|--help)  sed -n '2,10p' "$0" ;;
  *)          echo "usage: ./build-ipa.sh [--selftest|--ldid]" >&2; exit 2 ;;
esac
