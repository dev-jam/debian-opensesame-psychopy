#!/bin/sh
# Copyright (C) 2026 Bob Rosbag <mail@bobrosbag.nl>
# SPDX-License-Identifier: GPL-3.0-or-later
#
# build-wheels.sh - download the PyPI wheels of this project's wheel2deb
# packages in one pip run and repackage each with scripts/wheel2deb.sh into
# build/<package>/, the wheel next to the .deb, followed by lintian (E/W).
#
# Usage: scripts/build-wheels.sh [<package> ...]
#   Without arguments all packages in the table below; otherwise only the
#   named ones (Debian package names, e.g. python3-psychtoolbox ruff).
#   An older .deb of the same package in build/<package>/ is removed, so that
#   build/ keeps one version per package.
#
# The table holds what each package needs: the deb version (raise it to
# -0+devjamN+1 before rebuilding a package that was installed or published
# with the old one: a different deb with the same version confuses apt),
# extra Depends, and wheel2deb.sh's options. The wheel column is a PyPI name,
# or the URL of a wheel that is not on PyPI, pinned to a commit and with a
# #sha256= fragment, which pip checks.

set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
W2D=$here/scripts/wheel2deb.sh

# Not here (2026-11-27): python3-pyarrow, which debian-fastforward has as a
# real Debian build (26.0.1-1~ffwd13+u1) and which psychopy only suggests.
# wheel|version|package|deb version|extra Depends|options (VAR=value ...)
TABLE='
tree-sitter|0.26.1|python3-tree-sitter|0.26.1-0+devjam1||LICENSE_ID=Expat
tree-sitter-html|0.23.2|python3-tree-sitter-html|0.23.2-0+devjam1||
tree-sitter-javascript|0.25.0|python3-tree-sitter-javascript|0.25.0-0+devjam1||
tree-sitter-json|0.24.8|python3-tree-sitter-json|0.24.8-0+devjam1||
tree-sitter-python|0.25.0|python3-tree-sitter-python|0.25.0-0+devjam1||
tree-sitter-toml|0.7.0|python3-tree-sitter-toml|0.7.0-0+devjam1||
tree-sitter-yaml|0.7.2|python3-tree-sitter-yaml|0.7.2-0+devjam1||
ruff|0.17.6|ruff|0.17.6-0+devjam1|libgcc-s1|DROP=ruff/
fastnumbers|5.2.0|python3-fastnumbers|5.2.0-0+devjam1|libstdc++6 (>= 5), libgcc-s1|DROP=cpp
psychtoolbox|3.0.22.2|python3-psychtoolbox|3.0.22.2-0+devjam2|python3-numpy|LICENSE_ID=Expat
ffpyplayer|4.5.4|python3-ffpyplayer|4.5.4-0+devjam2||LICENSE_ID=LGPL-3
screeninfo|0.8.1|python3-screeninfo|0.8.1-0+devjam1||LICENSE_ID=Expat
https://github.com/open-cogsci/opensesame-windows-build-scripts/raw/dfa7f182bba75fdb91aa7a2af7a63f82667e878f/libs/expyriment-0.10.0+opensesame2-py3-none-any.whl#sha256=4ba7fd0e837596b687750bf928789e0c7a500e80befc2c8ff25f6405a26abea3|0.10.0+opensesame2|python3-expyriment|0.10.0+opensesame2-0+devjam1|python3-pygame, python3-opengl, python3-numpy|LICENSE_ID=GPL-3
'
# expyriment: the snapshot that OpenSesame's own installers use (Expyriment
# git e925e44, 2019-12-02, on the way to 1.0). Expyriment 1.0.1 from PyPI
# does not work with OpenSesame 4.1's xpyriment backend: control.initialize()
# raises on control.defaults.open_gl (now "opengl"), and coordinates2position
# and points2vertices were renamed. Its metadata says "GNU GPLv3" (1.0.1:
# GPL-3.0-or-later). OpenGL is on by default in OpenSesame (expyriment_opengl).

case "${1:-}" in
    -h|--help) sed -n '5,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

# The rows to build.
ROWS=$(printf '%s\n' "$TABLE" | grep '|')
if [ $# -gt 0 ]; then
    sel=
    for p in "$@"; do
        row=$(printf '%s\n' "$ROWS" | awk -F'|' -v p="$p" '$3 == p') || true
        [ -n "$row" ] || { echo "error: $p is not in the table" >&2; exit 1; }
        sel="$sel$row
"
    done
    ROWS=$(printf '%s' "$sel")
fi

WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT

# One pip run for every wheel. pip checks the hashes PyPI publishes.
# shellcheck disable=SC2046
pip download --no-deps --only-binary=:all: --python-version 3.13 \
    --platform manylinux_2_28_x86_64 --platform manylinux2014_x86_64 \
    -d "$WORK" $(printf '%s\n' "$ROWS" | awk -F'|' '{print ($1 ~ /:\/\//) ? $1 : $1 "==" $2}')

printf '%s\n' "$ROWS" | while IFS='|' read -r wheel version pkg debver extra opts; do
    case "$wheel" in
        *://*) norm=$(basename "${wheel%%#*}" | cut -d- -f1) ;;
        *) norm=$(printf '%s' "$wheel" | tr '-' '_') ;;
    esac
    whl=$(ls "$WORK/${norm}-${version}-"*.whl 2>/dev/null | head -n 1) || true
    [ -n "$whl" ] || { echo "error: no wheel for $wheel $version" >&2; exit 1; }
    out=$here/build/$pkg
    mkdir -p "$out"
    for old in "$out/${pkg}_"*.deb; do
        [ -e "$old" ] || continue
        case "$old" in *"_${debver}_"*) ;; *) echo "removing older $(basename "$old")"; rm -f "$old" ;; esac
    done
    cp "$whl" "$out/"
    echo "### $pkg $debver from $(basename "$whl")${opts:+ ($opts)}"
    # shellcheck disable=SC2086
    (cd "$out" && env $opts "$W2D" "$out/$(basename "$whl")" "$pkg" "$debver" "$extra")
    deb=$(ls "$out/${pkg}_${debver}_"*.deb)
    lintian -I -E --pedantic "$deb" 2>&1 | grep -E '^(E|W):' || echo "lintian: no E/W"
done
