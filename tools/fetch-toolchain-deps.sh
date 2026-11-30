#!/usr/bin/env bash
# The swift.org tarball links against libncurses.so.6, libxml2.so.2 and the
# ICU 72 sonames. This Ubuntu 26.04 ships none of them (ncursesw, libxml2.so.16,
# ICU 76+), and archive.ubuntu.com answers the pool index with 403, so take the
# packages from deb.debian.org and unpack them into a private prefix.
# Nothing is installed system-wide and sudo is never needed.
set -uo pipefail

PREFIX="$HOME/.swift-deps"
POOL="https://deb.debian.org/debian/pool/main"
mkdir -p "$PREFIX"
cd "$PREFIX" || exit 1

head_ok() { [ "$(curl -m 25 -sS -o /dev/null -w '%{http_code}' "$1" 2>/dev/null)" = "200" ]; }

fetch_pkg() { # fetch_pkg <pool-subdir> <filename-prefix> [explicit names...]
  local subdir="$1" prefix="$2"
  shift 2
  local name candidate

  for name in "$@"; do
    if head_ok "$POOL/$subdir/$name"; then
      curl -fsSLO "$POOL/$subdir/$name" || return 1
      printf '%s' "$name"
      return 0
    fi
  done

  # Fall back to scanning the pool index, newest filename first.
  while read -r candidate; do
    [ -n "$candidate" ] || continue
    if head_ok "$POOL/$subdir/$candidate"; then
      echo "  fetching $candidate (from index)" >&2
      curl -fsSLO "$POOL/$subdir/$candidate" || return 1
      printf '%s' "$candidate"
      return 0
    fi
  done < <(curl -fsSL "$POOL/$subdir/" 2>/dev/null \
           | grep -o "${prefix}[^\"]*_amd64\.deb" | sort -uVr | head -6)

  return 1
}

NCURSES="$(fetch_pkg n/ncurses 'libncurses6_' \
  libncurses6_6.5+20250216-2_amd64.deb libncurses6_6.4-4_amd64.deb)" \
  || { echo "error: no libncurses6 available" >&2; exit 1; }

LIBXML="$(fetch_pkg libx/libxml2 'libxml2_' \
  libxml2_2.9.14+dfsg-1.3~deb12u6_amd64.deb)" \
  || { echo "error: no libxml2 available" >&2; exit 1; }

ICU="$(fetch_pkg i/icu 'libicu72_' libicu72_72.1-3+deb12u1_amd64.deb libicu72_72.1-3_amd64.deb)" \
  || { echo "error: no libicu72 available" >&2; exit 1; }

echo "using: $NCURSES"
echo "       $LIBXML"
echo "       $ICU"

rm -rf "$PREFIX/root"
for deb in "$NCURSES" "$LIBXML" "$ICU"; do
  dpkg-deb -x "$deb" "$PREFIX/root" || exit 1
done

LIBDIR="$PREFIX/root/usr/lib/x86_64-linux-gnu"

# SwiftPM invokes the linker with a sanitised environment, so LD_LIBRARY_PATH
# does not reach it. The toolchain binaries carry an rpath of
# $ORIGIN/../lib/swift/linux, so the libraries have to live there to be found
# by every child process (swiftc, ld, swift-test) without any env at all.
TOOLCHAIN="${SWIFT_TOOLCHAIN:-$HOME/.swift-tc/swift-6.4.3-RELEASE-ubuntu24.04}"
RUNTIME="$TOOLCHAIN/usr/lib/swift/linux"
if [ -d "$RUNTIME" ]; then
  for soname in libncurses.so.6 libxml2.so.2 libicuuc.so.72 libicui18n.so.72 libicudata.so.72; do
    [ -e "$LIBDIR/$soname" ] || continue
    cp -L "$LIBDIR/$soname" "$RUNTIME/$soname" && echo "installed $soname into $RUNTIME"
  done
else
  echo "warning: $RUNTIME not found, skipping rpath install" >&2
fi

status=0
for soname in libncurses.so.6 libxml2.so.2 libicuuc.so.72 libicui18n.so.72 libicudata.so.72; do
  if [ -e "$LIBDIR/$soname" ]; then
    echo "ok: $soname -> $(readlink -f "$LIBDIR/$soname" 2>/dev/null | xargs basename 2>/dev/null)"
  else
    echo "MISSING: $soname"
    status=1
  fi
done
exit $status
