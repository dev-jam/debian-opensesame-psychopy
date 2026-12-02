#!/bin/sh
# wheel2deb.sh - repackage a manylinux wheel (cp313, abi3, py3-none-<platform>
# or none-any) as a binary .deb for Debian trixie.
#
# Usage: wheel2deb.sh <wheel> <debian-package-name> <version> "<extra Depends>"
# Example:
#   wheel2deb.sh pyarrow-26.0.1-cp313-cp313-manylinux_2_28_x86_64.whl \
#       python3-pyarrow 26.0.1-0+devjam1 "python3-numpy"
#
# The wheel is unpacked into /usr/lib/python3/dist-packages. Libraries that the
# wheel bundles (e.g. pyarrow/*.so, ffpyplayer.libs/) are shipped as-is, so the
# package does not follow Debian policy; it is meant for local use only.
#
# Environment:
#   KEEP_TESTS=1   keep the upstream test suites (<module>/tests) in the package
#   NO_STRIP=1     do not strip ELF objects
#   LICENSE_ID=ID  licence short name for the copyright file (e.g. Expat);
#                  overrides the wheel's metadata, which may have none or a
#                  non-standard name
#   DROP="P ..."   leave these top-level wheel paths out (e.g. "cpp" for C++
#                  sources that a wheel ships next to its module)

set -eu

usage() {
    cat <<EOF
Usage: ${0##*/} <wheel> <package-name> <version> ["<extra Depends>"]

Repackage a cp313, abi3, pure-Python (none-any) or native-program
(py3-none-<platform>, e.g. ruff) wheel as a .deb for Debian trixie.
Programs in the wheel's .data/scripts go to /usr/bin. The wheel has to be
downloaded first, for example:

  pip download --no-deps --only-binary=:all: --python-version 3.13 \\
      --platform manylinux_2_28_x86_64 psychtoolbox==3.0.22.2 -d whl
  ${0##*/} whl/psychtoolbox-3.0.22.2-cp37-abi3-manylinux_2_28_x86_64.whl \\
      python3-psychtoolbox 3.0.22.2-0+devjam1 "python3-numpy"

Environment:
  KEEP_TESTS=1   keep the upstream test suites (<module>/tests)
  NO_STRIP=1     do not strip ELF objects
  LICENSE_ID=ID  licence short name for the copyright file (e.g. Expat);
                 overrides the wheel's metadata
  DROP="P ..."   leave these top-level wheel paths out (e.g. "cpp")
EOF
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    -*) echo "error: unknown option $1" >&2; usage >&2; exit 1 ;;
esac
if [ $# -lt 3 ] || [ $# -gt 4 ]; then
    usage >&2
    exit 1
fi
if [ ! -f "$1" ]; then
    echo "error: wheel '$1' not found" >&2
    exit 1
fi

WHEEL=$(realpath "$1")
PKG=$2
VERSION=$3
EXTRA_DEPENDS=${4:-}
MAINTAINER="Bob Rosbag <debian@bobrosbag.nl>"
DIST=trixie

case "$WHEEL" in
    *-none-any.whl) ARCH=all ;;
    # py3-none-<platform>: a native program without a Python extension (ruff).
    *-cp313-cp313-*x86_64*.whl|*-cp3*-abi3-*x86_64*.whl|*-py3-none-*x86_64*.whl) ARCH=amd64 ;;
    *-cp313-cp313-*aarch64*.whl|*-cp3*-abi3-*aarch64*.whl|*-py3-none-*aarch64*.whl) ARCH=arm64 ;;
    *) echo "error: need a cp313, abi3, py3-none-<platform> or none-any wheel, got $WHEEL" >&2; exit 1 ;;
esac

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
ROOT=$WORK/root
SITE=$ROOT/usr/lib/python3/dist-packages
DOC=$ROOT/usr/share/doc/$PKG
mkdir -p "$SITE" "$ROOT/DEBIAN" "$DOC"
[ "$ARCH" = all ] || mkdir -p "$ROOT/usr/share/lintian/overrides"

# Unpack the wheel, without the paths named in DROP.
# shellcheck disable=SC2086
python3 -I - "$WHEEL" "$SITE" ${DROP:-} <<'PY'
import sys
import zipfile
wheel, dest, drop = sys.argv[1], sys.argv[2], [d.strip('/') for d in sys.argv[3:]]
with zipfile.ZipFile(wheel) as z:
    for member in z.namelist():
        if any(member == d or member.startswith(d + '/') for d in drop):
            continue
        z.extract(member, dest)
PY

DISTINFO=$(ls -d "$SITE"/*.dist-info | head -n 1)
UPSTREAM_NAME=$(sed -n 's/^Name: //p' "$DISTINFO/METADATA" | head -n 1)
UPSTREAM_VERSION=$(sed -n 's/^Version: //p' "$DISTINFO/METADATA" | head -n 1)
SUMMARY=$(sed -n 's/^Summary: //p' "$DISTINFO/METADATA" | head -n 1)
HOMEPAGE=$(sed -n 's/^Home-page: //p; s/^Project-URL: [Hh]omepage, //p' "$DISTINFO/METADATA" | head -n 1)
[ -n "$HOMEPAGE" ] || HOMEPAGE=$(sed -n 's/^Project-URL: [Rr]epository, //p' "$DISTINFO/METADATA" | head -n 1)
LICENSE=$(sed -n 's/^License-Expression: //p' "$DISTINFO/METADATA" | head -n 1)
if [ -z "$LICENSE" ]; then
    # Only take the License field when it is a short identifier, not a full text.
    LICENSE=$(sed -n 's/^License: //p' "$DISTINFO/METADATA" | head -n 1 | cut -c1-40)
fi
[ -n "$LICENSE" ] || LICENSE=unknown
# LICENSE_ID wins: for wheels without a licence and for non-standard names
# (ffpyplayer's "LGPL3" is LGPL-3 in the copyright format).
[ -z "${LICENSE_ID:-}" ] || LICENSE=$LICENSE_ID
AUTHOR=$(sed -n 's/^Author: //p' "$DISTINFO/METADATA" | head -n 1)
# Names from Author-email ('"A B" <a@b>, C <c@d>' -> 'A B, C').
AUTHOR_NAMES=$(sed -n 's/^Author-email: //p' "$DISTINFO/METADATA" | head -n 1 \
    | sed -E 's/ *<[^>]*>//g; s/"//g; s/^ +//; s/ +$//')
COPYRIGHT_RE='Copyright (\(C\) |\(c\) |© )?[0-9]{4}.*'
# Prefer a real copyright notice from the sources, then the author name, then
# the notice in the wheel's NOTICE or licence file, then the names from
# Author-email. Only the packages' own __init__.py files count as sources
# (sorted): other .py files can carry other projects' notices (psychtoolbox's
# _abi3_wheel.py has cibuildwheel's, pyarrow's vendored files Chromium's).
# NOTICE files come first because Apache projects put their notice there
# (pyarrow: The Apache Software Foundation) and third-party ones in LICENSE.
NOTICE=$(find "$SITE" -mindepth 2 -maxdepth 2 -name '__init__.py' -print0 | sort -z \
    | xargs -0 -r grep -hoE -m1 "$COPYRIGHT_RE" 2>/dev/null | head -n 1 || true)
LICENSE_NOTICE=$( { find "$DISTINFO" -type f -iname 'NOTICE*' -print0 2>/dev/null | sort -z
                    find "$DISTINFO" -type f \( -iname 'LICEN[CS]E*' -o -iname 'COPYING*' \) -print0 2>/dev/null | sort -z; } \
    | xargs -0 -r grep -hoE -m1 "$COPYRIGHT_RE" 2>/dev/null | head -n 1 || true)
if [ -n "$NOTICE" ]; then
    COPYRIGHT=$NOTICE
elif [ -n "$AUTHOR" ]; then
    COPYRIGHT=$AUTHOR
elif [ -n "$LICENSE_NOTICE" ]; then
    COPYRIGHT=$LICENSE_NOTICE
elif [ -n "$AUTHOR_NAMES" ]; then
    COPYRIGHT=$AUTHOR_NAMES
else
    COPYRIGHT="$UPSTREAM_NAME authors"
fi
COPYRIGHT=${COPYRIGHT#Copyright }
COPYRIGHT=${COPYRIGHT#(C) }
COPYRIGHT=${COPYRIGHT#(c) }
# Only the holder: "2018 Mario Kleiner. Licensed under MIT license." -> "2018 Mario Kleiner"
COPYRIGHT=$(printf '%s' "$COPYRIGHT" | sed -E 's/[.,;]? *(Licensed|All rights reserved).*$//')

# Mark the install as owned by the system package manager, not pip.
for d in "$SITE"/*.dist-info; do
    printf 'debian\n' > "$d/INSTALLER"
    rm -f "$d/RECORD" "$d/direct_url.json"
done

# Scripts from the wheel's .data/scripts go to /usr/bin.
for s in "$SITE"/*.data/scripts; do
    [ -d "$s" ] || continue
    mkdir -p "$ROOT/usr/bin"
    cp -a "$s"/. "$ROOT/usr/bin/"
done
rm -rf "$SITE"/*.data

find "$ROOT" -name '__pycache__' -type d -prune -exec rm -rf {} +
if [ "${KEEP_TESTS:-0}" != 1 ]; then
    find "$SITE" -mindepth 2 -maxdepth 2 -type d -name tests -prune -exec rm -rf {} +
fi

# Strip ELF objects; skip any file that strip cannot handle.
if [ "${NO_STRIP:-0}" != 1 ]; then
    find "$SITE" -type f \( -name '*.so' -o -name '*.so.*' \) | while read -r f; do
        strip --strip-unneeded --remove-section=.comment --remove-section=.note "$f" 2>/dev/null \
            || echo "warning: could not strip $f" >&2
    done
fi

# Normalise permissions.
find "$ROOT/usr" -type d -exec chmod 0755 {} +
find "$ROOT/usr" -type f -exec chmod 0644 {} +
find "$ROOT/usr" -type f \( -name '*.so' -o -name '*.so.*' \) -exec chmod 0644 {} +
[ -d "$ROOT/usr/bin" ] && chmod 0755 "$ROOT/usr/bin"/*

# copyright: machine-readable header plus the licence files from the wheel.
{
    echo "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/"
    echo "Upstream-Name: $UPSTREAM_NAME"
    [ -n "$HOMEPAGE" ] && echo "Source: $HOMEPAGE"
    echo "Comment: Repackaged from the upstream wheel $(basename "$WHEEL")."
    [ -n "${DROP:-}" ] && echo " Left out of the wheel: ${DROP}."
    if [ "$ARCH" != all ]; then
        echo " The wheel bundles third-party shared libraries; their licences are"
        echo " included below where the wheel ships them."
    fi
    echo
    echo "Files: *"
    echo "Copyright: $COPYRIGHT"
    echo "License: $LICENSE"
    for lic in $(find "$DISTINFO" -type f \( -iname 'LICEN[CS]E*' -o -iname 'COPYING*' -o -iname 'NOTICE*' \) | sort); do
        echo " ."
        # The full GPL text (version 2 or 3): point to Debian's copy instead.
        gplv=$(printf '%s' "$LICENSE" | sed -n 's/^GPL-\([23]\).*/\1/p')
        if [ -n "$gplv" ] && grep -m1 -v '^[[:space:]]*$' "$lic" | grep -q 'GNU GENERAL PUBLIC LICENSE'; then
            echo " On Debian systems, the complete text of the GNU General Public License"
            echo " version $gplv can be found in \"/usr/share/common-licenses/GPL-$gplv\"."
            continue
        fi
        echo " ==> $(basename "$lic") <=="
        sed -e 's/^[[:space:]]*$/./' -e 's/^/ /' "$lic"
    done
} > "$DOC/copyright"

# changelog.Debian.gz (reproducible: no timestamp in the gzip header).
DATE=$(date -R)
cat > "$WORK/changelog" <<EOF
$PKG ($VERSION) $DIST; urgency=medium

  * Local repackaging of the upstream wheel $UPSTREAM_NAME $UPSTREAM_VERSION
    for Debian $DIST.${DROP:+
  * Left out of the wheel: $DROP.}

 -- $MAINTAINER  $DATE
EOF
gzip -9n -c "$WORK/changelog" > "$DOC/changelog.Debian.gz"

# Lintian overrides, one comment line per override; only needed when the
# wheel ships compiled code.
if [ "$ARCH" != all ]; then
cat > "$ROOT/usr/share/lintian/overrides/$PKG" <<EOF
# The wheel bundles its own copies of third-party libraries; that is the
# point of this repack, which avoids a source build against trixie.
$PKG: embedded-library *
# Bundled libraries are copied from the manylinux build as they are.
$PKG: shared-library-lacks-prerequisites *
# The wheel's licence file (e.g. pyarrow's LICENSE.txt) contains the full
# Apache 2.0 text followed by notices of the bundled libraries.
$PKG: copyright-file-contains-full-apache-2-license
EOF
fi
case "$LICENSE" in
    LGPL*)
        mkdir -p "$ROOT/usr/share/lintian/overrides"
        {
            echo "# The wheel's licence file (e.g. ffpyplayer's COPYING) is the full LGPL"
            echo "# text; it is copied as it is, like the wheel's other licence files."
            echo "$PKG: copyright-not-using-common-license-for-lgpl"
        } >> "$ROOT/usr/share/lintian/overrides/$PKG" ;;
esac
# Fonts the wheel bundles and loads from its own directory (expyriment's
# FreeFont): they can be another version than Debian's font package, so they
# stay, and text looks as it does with the upstream wheel.
if [ -n "$(find "$SITE" -type f \( -iname '*.ttf' -o -iname '*.otf' \) -print -quit)" ]; then
    mkdir -p "$ROOT/usr/share/lintian/overrides"
    {
        echo "# The wheel's own fonts, loaded from the package directory; they can differ"
        echo "# from the same-named fonts in Debian, so they are not replaced by links."
        echo "$PKG: duplicate-font-file *"
    } >> "$ROOT/usr/share/lintian/overrides/$PKG"
fi
# lintian's copyright-without-copyright-notice wants a year after "Copyright"
# somewhere in the copyright file (the same test as lintian's).
if ! LC_ALL=C.UTF-8 grep -qiP '(?:Copyright|Copr\.|\x{00A9})(?:.*|[\(C\):\s]+)\b\d{4}\b|\bpublic(?:\s+|-)domain\b' "$DOC/copyright"; then
    mkdir -p "$ROOT/usr/share/lintian/overrides"
    {
        echo "# Upstream names the copyright holder without a year (wheel metadata"
        echo "# and licence file); no year is made up here."
        echo "$PKG: copyright-without-copyright-notice"
    } >> "$ROOT/usr/share/lintian/overrides/$PKG"
fi
# Programs from .data/scripts come without manual pages.
if [ -d "$ROOT/usr/bin" ]; then
    mkdir -p "$ROOT/usr/share/lintian/overrides"
    {
        echo "# The wheel ships no manual pages for the programs in /usr/bin."
        for b in "$ROOT/usr/bin"/*; do
            echo "$PKG: no-manual-page [usr/bin/$(basename "$b")]"
        done
    } >> "$ROOT/usr/share/lintian/overrides/$PKG"
fi

if [ "$ARCH" = all ]; then
    # Pure Python: any Python 3 interpreter will do.
    DEPENDS="python3:any"
else
    case "$WHEEL" in
        *-abi3-*)
            # Stable ABI: works with any CPython 3 from the wheel's minimum on.
            DEPENDS="python3 (>= 3.13~), libc6 (>= 2.28)" ;;
        *-py3-none-*)
            # A native program, no Python extension (manylinux glibc floor);
            # python3:any for the dist-info that goes to dist-packages.
            DEPENDS="python3:any, libc6 (>= 2.28)" ;;
        *)
            # Compiled for CPython 3.13 (trixie) against glibc >= 2.28 (manylinux).
            DEPENDS="python3 (>= 3.13~), python3 (<< 3.14), libc6 (>= 2.28)" ;;
    esac
fi
[ -n "$EXTRA_DEPENDS" ] && DEPENDS="$DEPENDS, $EXTRA_DEPENDS"
SIZE=$(du -sk "$ROOT/usr" | cut -f1)
[ -n "$SUMMARY" ] || SUMMARY="$UPSTREAM_NAME Python module"
SUMMARY=$(printf '%s' "$SUMMARY" | sed -E 's/^(A|An|The) +//; s/\.$//' | cut -c1-72)

{
    echo "Package: $PKG"
    echo "Version: $VERSION"
    echo "Architecture: $ARCH"
    echo "Maintainer: $MAINTAINER"
    echo "Installed-Size: $SIZE"
    echo "Depends: $DEPENDS"
    echo "Section: python"
    echo "Priority: optional"
    [ -n "$HOMEPAGE" ] && echo "Homepage: $HOMEPAGE"
    echo "Description: $SUMMARY"
    echo " Local repackaging of the upstream wheel of $UPSTREAM_NAME"
    if [ "$ARCH" = all ]; then
        echo " $UPSTREAM_VERSION for Debian $DIST."
    else
        echo " $UPSTREAM_VERSION for Debian $DIST. Shared libraries that the wheel"
        echo " bundles are shipped unchanged."
    fi
} > "$ROOT/DEBIAN/control"

# Byte-compile on install and clean up on removal, like dh_python3 does.
cat > "$ROOT/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = configure ] && command -v py3compile >/dev/null 2>&1; then
    py3compile -p $PKG
fi
EOF
cat > "$ROOT/DEBIAN/prerm" <<EOF
#!/bin/sh
set -e
if command -v py3clean >/dev/null 2>&1; then
    py3clean -p $PKG
fi
EOF
chmod 0755 "$ROOT/DEBIAN/postinst" "$ROOT/DEBIAN/prerm"

OUT=${PKG}_${VERSION}_${ARCH}.deb
dpkg-deb --root-owner-group -Zxz --build "$ROOT" "$OUT"
echo "built $OUT"
