#!/bin/sh
# Runs inside a fresh trixie chroot (see run.sh; run.sh --lab for the lab
# PCs' apt stack). Starts the OpenSesame GUI five ways, 60 s each, prints
# the end of each log and lists (then kills) every process that is still
# running afterwards.
#   1. root, offscreen, QtWebEngine sandbox off, Chromium --disable-gpu
#   2. labuser, offscreen, sandbox on, --disable-gpu
#   3. labuser, under Xvfb (QT_QPA_PLATFORM=xcb), sandbox on, no flags
#   4. as 3, with --disable-gpu
#   5. as 3, after installing mesa-vulkan-drivers (lavapipe, a software
#      Vulkan driver; only a Recommends of libvulkan1, so not in runs 1-4)
# 2026-11-27: runs 1 and 2 kept running; run 3 aborted (exit 134, "GLOzone
# not found for unknown") after ANGLE's Vulkan and EGL initialisation failed.
# OpenSesame sets --disable-gpu itself only on macOS
# (libqtopensesame/__main__.py). Runs 4 and 5 tell whether the flag, or a
# Vulkan driver without the flag, is enough under Xvfb.
set -u
export DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
echo "### apt-get install: the local debs + python3-pyqt5, xvfb, xauth (no Recommends)"
apt-get install -y --no-install-recommends /tmp/debs/*.deb python3-pyqt5 xvfb xauth > /tmp/apt.log 2>&1; echo "apt exit=$?"
grep -E '^E:|unmet' /tmp/apt.log | head
echo "packages installed in total: $(dpkg-query -W | wc -l)"
echo "stack: $(dpkg-query -W -f='${Package} ${Version}; ' libqt6webenginecore6 python3-pyqt6 python3-pyqt6.qtwebengine mesa-libgallium 2>/dev/null)"

# Error lines counted (Qt's own category lines left out), then the last lines.
summary() {
    grep -v -E '^qt\.|propagateSizeHints' "$1" \
        | grep -E 'Traceback|Error|ERROR|Exception|FATAL|Fatal|Goodbye|Aborted|Check failed' \
        | sed 's/[0-9]\{4,\}/N/g; s/^\[[^]]*\]//' | sort | uniq -c | sort -rn | head -10
    echo "  log lines: $(wc -l < "$1"), 'Workspace updated': $(grep -c 'Workspace updated' "$1")"
    echo "  last lines of $1:"
    grep -v -E '^qt\.|propagateSizeHints' "$1" | tail -n 15 | cut -c1-200 | sed 's/^/    /'
}

# Every process that is not PID 1 (mmdebstrap), this script or one of its
# ancestors is a leftover of the last run: list it, then kill it. This runs
# in mmdebstrap's own PID namespace, so it cannot reach processes outside it.
leftovers() {
    keep=" 1 $$ "
    p=$$
    while [ -n "$p" ] && [ "$p" -gt 1 ]; do
        p=$(sed 's/.*) //' "/proc/$p/stat" | cut -d' ' -f2)
        keep="$keep$p "
    done
    n=0
    for d in /proc/[0-9]*; do
        p=${d#/proc/}
        case "$keep" in *" $p "*) continue ;; esac
        ppid=$(sed 's/.*) //' "$d/stat" 2>/dev/null | cut -d' ' -f2)
        [ -n "$ppid" ] && [ "$ppid" != "$$" ] || continue
        cmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null | cut -c1-160)
        [ -n "$cmd" ] || continue
        echo "  left running: pid $p (parent $ppid): $cmd"
        n=$((n + 1))
        kill -9 "$p" 2>/dev/null
    done
    echo "  left running after the run: $n process(es), killed"
}

useradd -m labuser || echo "useradd failed (passwd not in the chroot?)"
cd /tmp || exit 1

echo "### 1. opensesame as root, offscreen, QTWEBENGINE_DISABLE_SANDBOX=1, --disable-gpu, 60 s"
HOME=/root QT_QPA_PLATFORM=offscreen QTWEBENGINE_DISABLE_SANDBOX=1 QTWEBENGINE_CHROMIUM_FLAGS=--disable-gpu \
    timeout -k 10 -s TERM 60 opensesame > /tmp/os-1.log 2>&1
echo "exit=$? (124 = still running after 60 s, 134 = aborted)"; summary /tmp/os-1.log; leftovers

echo "### 2. opensesame as labuser, offscreen, sandbox on, --disable-gpu, 60 s"
runuser -u labuser -- env HOME=/home/labuser LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen QTWEBENGINE_CHROMIUM_FLAGS=--disable-gpu \
    timeout -k 10 -s TERM 60 opensesame > /tmp/os-2.log 2>&1
echo "exit=$? (124 = still running after 60 s, 134 = aborted)"; summary /tmp/os-2.log; leftovers

echo "### 3. opensesame as labuser, Xvfb (xcb), sandbox on, no flags, 60 s"
runuser -u labuser -- env HOME=/home/labuser LANG=C.UTF-8 QT_QPA_PLATFORM=xcb \
    timeout -k 10 -s TERM 60 xvfb-run -a -s '-screen 0 1280x1024x24 -nolisten tcp' opensesame > /tmp/os-3.log 2>&1
echo "exit=$? (124 = still running after 60 s, 134 = aborted)"; summary /tmp/os-3.log; leftovers

echo "### 4. opensesame as labuser, Xvfb (xcb), sandbox on, --disable-gpu, 60 s"
runuser -u labuser -- env HOME=/home/labuser LANG=C.UTF-8 QT_QPA_PLATFORM=xcb QTWEBENGINE_CHROMIUM_FLAGS=--disable-gpu \
    timeout -k 10 -s TERM 60 xvfb-run -a -s '-screen 0 1280x1024x24 -nolisten tcp' opensesame > /tmp/os-4.log 2>&1
echo "exit=$? (124 = still running after 60 s, 134 = aborted)"; summary /tmp/os-4.log; leftovers

echo "### 5. opensesame as labuser, Xvfb (xcb), sandbox on, no flags, with mesa-vulkan-drivers, 60 s"
apt-get install -y --no-install-recommends mesa-vulkan-drivers > /tmp/apt-5.log 2>&1; echo "apt exit=$?"
echo "  Vulkan drivers: $(ls /usr/share/vulkan/icd.d 2>/dev/null | tr '\n' ' ')"
runuser -u labuser -- env HOME=/home/labuser LANG=C.UTF-8 QT_QPA_PLATFORM=xcb \
    timeout -k 10 -s TERM 60 xvfb-run -a -s '-screen 0 1280x1024x24 -nolisten tcp' opensesame > /tmp/os-5.log 2>&1
echo "exit=$? (124 = still running after 60 s, 134 = aborted)"; summary /tmp/os-5.log; leftovers
