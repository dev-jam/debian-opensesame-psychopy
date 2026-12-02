#!/bin/bash
# Copyright (C) 2026 Bob Rosbag <mail@bobrosbag.nl>
# SPDX-License-Identifier: GPL-3.0-or-later
#
# build-src.sh - build one source package of this project with sbuild for
# trixie (arch-all), run lintian, and copy the results to build/<source>/.
#
# Usage: scripts/build-src.sh <source> <upstream-version> <orig tarball> <debian dir>
# Example:
#   scripts/build-src.sh datamatrix 1.0.20 datamatrix-1.0.20.tar.gz datamatrix-debian
# Environment:
#   EXTRA_DEBS="a.deb b.deb"  local debs for the build chroot (sbuild
#                             --extra-package), e.g. <!nocheck> test build-deps
#   WORKDIR=DIR               where to unpack and build (default: a new
#                             directory under ${TMPDIR:-/tmp})
# The Debian version comes from <debian dir>/changelog. Lintian output is
# filtered to E: and W: lines.

set -euo pipefail

usage() { sed -n '5,18p' "$0" | sed 's/^# \{0,1\}//'; }
case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    -*) echo "error: unknown option $1" >&2; usage >&2; exit 1 ;;
esac
[ $# -eq 4 ] || { usage >&2; exit 1; }

src=$1 uv=$2 orig=$(realpath "$3") deb=$(realpath "$4")
here=$(cd "$(dirname "$0")/.." && pwd)
T=$here/build/$src
B=${WORKDIR:-$(mktemp -d "${TMPDIR:-/tmp}/build-src.XXXXXX")}/$src
ver=$(dpkg-parsechangelog -l "$deb/changelog" -S Version)
mkdir -p "$B/out" "$T"
cd "$B"
ext=${orig##*.tar.}
cp "$orig" "${src}_${uv}.orig.tar.$ext"
mkdir "$src-$uv" && tar xf "${src}_${uv}.orig.tar.$ext" -C "$src-$uv" --strip-components=1
cp -a "$deb" "$src-$uv/debian"
(cd "$src-$uv" && dpkg-source -b . >/dev/null)
cd out
extra=(); for e in ${EXTRA_DEBS:-}; do extra+=("--extra-package=$e"); done
if DEBEMAIL=debian@bobrosbag.nl sbuild -d trixie --arch-all --no-run-lintian "${extra[@]}" "../${src}_${ver}.dsc" >/dev/null 2>&1; then
    echo "sbuild: ok"
else
    echo "sbuild: FAILED (log: $B/out/${src}_${ver}_amd64.build)"
fi
grep -E '^Status:' ./*_amd64.build || true
cp -a ../"${src}_${uv}.orig.tar.$ext" ../"${src}_${ver}".debian.tar.xz ../"${src}_${ver}.dsc" \
    ./*.deb ./*.changes ./*.buildinfo "$T"/ 2>/dev/null || true
cp -L "${src}_${ver}_amd64.build" "$T"/
echo "--- lintian (E/W only; I/P/X/N/M/O hidden)"
out=$(lintian -I -E --pedantic "../${src}_${ver}.dsc" ./*.deb 2>&1 || true)
printf '%s\n' "$out" | grep -v -E '^(I|P|X|N|M|O):' | grep . || echo "(none)"
echo "results: $T"
