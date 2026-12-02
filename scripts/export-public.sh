#!/bin/sh
# Copyright (C) 2026 Bob Rosbag <mail@bobrosbag.nl>
# SPDX-License-Identifier: GPL-3.0-or-later
#
# export-public.sh - copy the public part of this working tree (the
# <source>-debian/ directories, scripts/ and the files in public/) into a
# clone of the public repository. Notes (CLAUDE.md, PROGRESS.md,
# UPDATING.md, closures/) and build/ stay here. Files that no longer exist
# here are removed there. Commit and push in the clone yourself.
#
# Usage: scripts/export-public.sh <clone of the public repository>

set -eu

case "${1:-}" in
    -h|--help|'') sed -n '5,11p' "$0" | sed 's/^# \{0,1\}//'; [ -n "${1:-}" ]; exit $? ;;
esac
here=$(cd "$(dirname "$0")/.." && pwd)
target=$(realpath "$1")

if [ ! -d "$target/.git" ]; then
    echo "error: $target is not the top of a git clone" >&2
    exit 1
fi
if [ "$target" = "$here" ]; then
    echo "error: the target is this working tree" >&2
    exit 1
fi

# The <source>-debian/ directories and scripts/; everything else in the
# target's top level (README.md, COPYING, .gitignore, .git) is left alone
# by --delete, because it is excluded.
rsync -a --delete \
    --exclude='__pycache__/' \
    --include='/*-debian/***' --include='/scripts/***' --exclude='/*' \
    "$here/" "$target/"

cp "$here/public/COPYING" "$here/public/.gitignore" "$target/"

# README.md with the current table of source packages and versions.
table=$(
    printf '| Source package | Version |\n| --- | --- |\n'
    for d in "$here"/*-debian; do
        printf '| `%s` | %s |\n' \
            "$(dpkg-parsechangelog -l "$d/changelog" -S Source)" \
            "$(dpkg-parsechangelog -l "$d/changelog" -S Version)"
    done
)
awk -v table="$table" '$0 == "PACKAGE_TABLE" { print table; next } { print }' \
    "$here/public/README.md" > "$target/README.md"

echo "exported to $target; review with: git -C $target status"
