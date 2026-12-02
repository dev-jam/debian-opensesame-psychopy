#!/bin/sh
# Runs inside a fresh trixie chroot made by run.sh --experimentation (the lab
# PCs' apt sources plus dev-jam's experimentation component), with an empty
# deb directory: nothing comes from build/, everything from the repositories.
#
# It installs by name only the packages of experimentation that no package
# there depends on or recommends (the plugins, the osweb extension, ...),
# found from the component's Packages index, with Recommends, as on the lab
# PCs (LB_APT_RECOMMENDS="true"; mmdebstrap's chroot has
# Apt::Install-Recommends false, so it is switched on here). Everything else
# (python3-opensesame, psychopy, Sigmund Analyst, the libraries) has to come
# in by itself. Then:
#   1. which of the component's packages are installed, and whether in the
#      version that experimentation has;
#   2. every module of every OpenSesame plugin and extension imports;
#   3. the checks of opensesame-plugins.sh (its install step finds no local
#      debs and only adds pygame and pytest). For its osweb steps, pass the
#      unpacked osweb orig as the third argument of run.sh.
set -u
export DEBIAN_FRONTEND=noninteractive HOME=/root LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen SDL_VIDEODRIVER=dummy

LIST=$(ls /var/lib/apt/lists/*_dists_trixie_experimentation_binary-amd64_Packages* 2>/dev/null | head -n 1)
[ -n "$LIST" ] || { echo "error: no experimentation index in /var/lib/apt/lists (run.sh --experimentation?)"; exit 1; }
/usr/lib/apt/apt-helper cat-file "$LIST" > /tmp/exp-Packages
echo "### the experimentation component: $(grep -c '^Package:' /tmp/exp-Packages) packages"

# Package and version of every stanza, and the top-level packages: those that
# no Depends, Pre-Depends or Recommends of the component names (directly or
# through a Provides, e.g. opensesame-core -> python3-opensesame).
awk '/^Package:/ {p = $2} /^Version:/ {print p, $2}' /tmp/exp-Packages | sort > /tmp/exp-versions
TOP=$(awk '
    function needs(s,   n, i, a, d) {
        n = split(s, a, /[,|]/)
        for (i = 1; i <= n; i++) {
            d = a[i]; sub(/\(.*\)/, "", d); sub(/:any/, "", d); gsub(/[ \t]/, "", d)
            if (d != "") need[d] = 1
        }
    }
    /^Package:/ { p = $2; pkgs[p] = 1 }
    /^Provides:/ {
        n = split(substr($0, 11), a, /,/)
        for (i = 1; i <= n; i++) { d = a[i]; sub(/\(.*\)/, "", d); gsub(/[ \t]/, "", d); prov[d] = p }
    }
    /^(Depends|Pre-Depends|Recommends):/ { needs(substr($0, index($0, ":") + 1)) }
    END {
        for (d in need) if (d in prov) need[prov[d]] = 1
        for (p in pkgs) if (!(p in need)) print p
    }' /tmp/exp-Packages | sort | tr '\n' ' ')
echo "### apt-get install of the $(echo $TOP | wc -w) top-level packages (with Recommends): $TOP"
# shellcheck disable=SC2086
apt-get install -y -o APT::Install-Recommends=true $TOP > /tmp/apt-repo.log 2>&1; echo "apt exit=$?"
grep -E '^E:|unmet|Depends:|broken' /tmp/apt-repo.log | head
echo "set up by apt: $(grep -c '^Setting up' /tmp/apt-repo.log) packages; installed in total: $(dpkg-query -W | wc -l)"

echo "### 1. the component's packages on this system"
inst=0 other=0 missing=''
while read -r pkg ver; do
    have=$(dpkg-query -W -f='${db:Status-Abbrev}|${Version}' "$pkg" 2>/dev/null) || have=
    case "$have" in
        ii*)
            # dpkg compares: 0:2.2.592.0-1~w2d0 and 2.2.592.0-1~w2d0 are equal
            if dpkg --compare-versions "${have#*|}" eq "$ver"; then
                inst=$((inst + 1))
            else
                other=$((other + 1))
                from=$(apt-cache policy "$pkg" | awk -v v="${have#*|}" '$0 ~ " " v " " {getline; print $2, $3; exit}')
                echo "  other version: $pkg ${have#*|} from ${from:-?} (experimentation: $ver)"
            fi ;;
        *) missing="$missing $pkg" ;;
    esac
done < /tmp/exp-versions
echo "  installed in the experimentation version: $inst of $(wc -l < /tmp/exp-versions); another version: $other"
echo "  not installed:${missing:- none}"
echo "  versions: $(dpkg-query -W -f='${Package} ${Version}; ' python3-opensesame psychopy python3-pyqt-code-editor python3-screeninfo python3-sounddevice python3-esprima 2>/dev/null)"

echo "### 2. every module of the OpenSesame plugins and extensions"
timeout 300 python3 -I -W ignore - <<'PY' 2>&1 | grep -v -E '^qt\.|pygame (2|community)|Hello from|avx2' | tail -25
import importlib, pkgutil
# As OpenSesame does at start-up: its logger, and QtWebEngineWidgets before
# the QApplication (the analytics extension needs both).
from libopensesame.oslogging import oslogger
oslogger.start('repo-install')
from qtpy import QtWebEngineWidgets
from qtpy.QtWidgets import QApplication
app = QApplication([])
import opensesame_plugins, opensesame_extensions
names, bad = [], []
for ns in (opensesame_plugins, opensesame_extensions):
    def onerror(name):
        bad.append((name, 'error while walking the package'))
    for m in pkgutil.walk_packages(ns.__path__, ns.__name__ + '.', onerror=onerror):
        names.append(m.name)
for name in names:
    try:
        importlib.import_module(name)
    except BaseException as e:
        bad.append((name, (f'{type(e).__name__}: {e}'.splitlines() or [''])[0][:160]))
groups = sorted({'.'.join(n.split('.')[:2]) for n in names})
print(len(names) - len(bad), 'of', len(names), 'modules import; groups:', ' '.join(g.split('.', 1)[1] for g in groups))
for name, err in bad:
    print('  FAILED', name, '|', err)
PY

echo "### 3. the checks of opensesame-plugins.sh"
sh /tmp/chroot-tests/opensesame-plugins.sh
