#!/bin/sh
# Copyright (C) 2026 Bob Rosbag <mail@bobrosbag.nl>
# SPDX-License-Identifier: GPL-3.0-or-later
#
# run.sh - run one of the test scripts in this directory inside a fresh trixie
# chroot (mmdebstrap --mode=unshare, no root, nothing kept).
#
# Usage: scripts/chroot-tests/run.sh [--lab | --experimentation] <test script> <deb dir> [<tests dir>]
#   The debs are copied to /tmp/debs (the directory may be empty), the script
#   to /tmp (same name), every script of this directory to /tmp/chroot-tests
#   and, if given, an upstream tests/ directory to /tmp/ostests/tests (for
#   opensesame-core.sh). The scripts install /tmp/debs/*.deb with apt.
#   Without --lab the chroot has trixie, trixie-updates and trixie-security
#   (main). With --lab it has the apt sources and pins of the lab PCs
#   (lab.sources, lab.pref: backports, proposed-updates, debian-fastforward,
#   dev-jam) and is upgraded to them before the test script runs.
#   --experimentation: as --lab, plus dev-jam's experimentation component
#   (lab.sources itself stays as the lab PCs have it).
# Processes still running in the chroot after the test script are listed and
# killed: only those whose root is the chroot (never pkill -f: it can hit the
# caller's own processes). --skip=zombie-reaping: otherwise mmdebstrap's
# PID 1 waits for every such process to end, and Ctrl-C cannot stop it
# (a hang of over 10 minutes, twice, on 2026-11-27).
# The test script runs without DISPLAY, WAYLAND_DISPLAY and XAUTHORITY: the
# chroot has no network namespace of its own, so with the caller's DISPLAY a
# program in it reaches the caller's X server through its abstract socket
# (2026-11-27: "Authorization required" in an offscreen run). Runs that need
# a display start their own Xvfb.

set -eu
usage() { sed -n '5,28p' "$0" | sed 's/^# \{0,1\}//'; }
lab='' exp=''
case "${1:-}" in
    --lab) lab=1; shift ;;
    --experimentation) lab=1; exp=1; shift ;;
esac
[ $# -ge 2 ] || { usage; exit 1; }
here=$(dirname "$(realpath "$0")")
script=$(realpath "$1"); debs=$(realpath "$2"); tests=${3:+$(realpath "$3")}
copy_tests='true'
[ -n "$tests" ] && copy_tests="copy-in $tests /tmp/ostests"
debfiles=$(ls "$debs"/*.deb 2>/dev/null | tr '\n' ' ') || true
copy_debs='true'
[ -n "$debfiles" ] && copy_debs="copy-in $debfiles /tmp/debs"
sources=$here/lab.sources
if [ -n "$exp" ]; then
    sources=$(mktemp --suffix=.sources)
    trap 'rm -f "$sources"' EXIT
    sed 's/^Components: main tools science$/Components: main tools science experimentation/' "$here/lab.sources" > "$sources"
    grep -q '^Components: main tools science experimentation$' "$sources" \
        || { echo "error: no dev-jam 'Components: main tools science' line in lab.sources" >&2; exit 1; }
fi

# --lab: the keys named in lab.sources (Signed-By). mmdebstrap's own apt runs
# outside the chroot and reads them on the host; apt inside the chroot needs
# them at the same paths. ca-certificates: apt inside the chroot fetches
# from the https repositories.
ffkey=/usr/share/debian-fastforward/pgp-keys/deb.fastforward.debian.net.pgp
djkey=/usr/share/keyrings/dev-jam.asc
set --
if [ -n "$lab" ]; then
    for k in "$ffkey" "$djkey"; do
        [ -r "$k" ] || { echo "error: --lab needs $k (named in lab.sources)" >&2; exit 1; }
    done
    set -- --include=ca-certificates \
      --setup-hook="mkdir -p \"\$1/etc/apt/preferences.d\" \"\$1$(dirname "$ffkey")\" \"\$1$(dirname "$djkey")\"" \
      --setup-hook="copy-in $here/lab.pref /etc/apt/preferences.d" \
      --setup-hook="copy-in $ffkey $(dirname "$ffkey")" \
      --setup-hook="copy-in $djkey $(dirname "$djkey")" \
      --customize-hook='chroot "$1" env DEBIAN_FRONTEND=noninteractive apt-get -q -y dist-upgrade > /dev/null; echo "--lab: apt-get dist-upgrade exit=$?"'
fi

# Not exec: with --experimentation the temporary sources file is removed
# afterwards (trap).
mmdebstrap --mode=unshare --variant=apt --quiet --include=passwd \
  --skip=zombie-reaping "$@" \
  --customize-hook='mkdir -p "$1/tmp/debs" "$1/tmp/ostests" "$1/tmp/chroot-tests"' \
  --customize-hook="$copy_debs" \
  --customize-hook="copy-in $(ls "$here"/*.sh | tr '\n' ' ') /tmp/chroot-tests" \
  --customize-hook="$copy_tests" \
  --customize-hook="copy-in $script /tmp" \
  --customize-hook="chroot \"\$1\" env -u DISPLAY -u WAYLAND_DISPLAY -u XAUTHORITY sh /tmp/$(basename "$script")" \
  --customize-hook='for d in /proc/[0-9]*; do [ "$(readlink "$d/root" 2>/dev/null)" = "$1" ] || continue; echo "left running in the chroot, killed: ${d#/proc/} $(tr "\0" " " < "$d/cmdline" 2>/dev/null | cut -c1-150)"; kill -9 "${d#/proc/}" 2>/dev/null; done; true' \
  trixie /dev/null ${lab:+"$sources"}
