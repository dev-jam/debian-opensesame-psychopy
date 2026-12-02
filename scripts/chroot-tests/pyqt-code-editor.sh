#!/bin/sh
# Runs inside a fresh trixie chroot (see run.sh). Installs /tmp/debs/*.deb
# without Recommends and checks pyqt-code-editor: jedi completion, bracket
# matching per language and ruff's lint markers (both with or without the
# grammar and ruff debs in /tmp/debs; the lines say which), detect-indent,
# sigmund-analyst for 20 s, and the purge of python3-tree-sitter.
set -u
export DEBIAN_FRONTEND=noninteractive HOME=/root LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen
echo "### apt-get install ./*.deb (no Recommends)"
apt-get install -y --no-install-recommends /tmp/debs/*.deb > /tmp/apt.log 2>&1; echo "apt exit=$?"; tail -3 /tmp/apt.log
dpkg-query -W -f='${db:Status-Abbrev} ${Package} ${Version}\n' python3-pyqt-code-editor python3-detect-indent python3-opensesame-extension-sigmund python3-tree-sitter 'python3-tree-sitter-*' ruff 2>/dev/null
echo "packages installed in total: $(dpkg-query -W | wc -l)"
echo "### python checks"
python3 -I - <<'PY'
import os
from qtpy.QtWidgets import QApplication
app = QApplication([])
import qtpy, pyqt_code_editor.app, tree_sitter, detect_indent
print("qtpy:", qtpy.API_NAME, "| QT_API:", os.environ.get('QT_API'), "| tree_sitter from", tree_sitter.__file__)
from pyqt_code_editor import settings
from pyqt_code_editor.worker import settings as wset
for n, v in settings: setattr(wset, n, v)
from pyqt_code_editor.worker.languages import python as wp
from pyqt_code_editor.code_editors import create_editor
print("jedi:", [c['name'] for c in wp.complete("import os\nos.pa", 15, None, False, False, None, None)][:3])
# Bracket matching needs the grammar debs (python3-tree-sitter-<lang>): [] without
# them. Lint markers need ruff: {} and one logged error without it.
from pyqt_code_editor.worker.languages import generic
import importlib.util as u
samples = {'python': 'f(a[1])', 'javascript': 'f(a[1]);', 'json': '{"a": [1]}',
           'html': '<p>(a)</p>', 'toml': 'a = [1, [2]]', 'yaml': 'a: [1, {b: 2}]'}
for lang, code in samples.items():
    have = bool(u.find_spec('tree_sitter_' + lang))
    print("brackets", lang, "(grammar installed: %s):" % have, generic.matching_brackets(code, lang))
print("ruff on 'import os' (ruff installed: %s):" % bool(__import__('shutil').which('ruff')),
      wp.check("import os\n"))
print("detect_indent via JS editor:", repr(create_editor(language='javascript').detect_indentation_style()))
PY
echo "### sigmund-analyst, 20 s"
timeout -k 10 -s TERM 20 sigmund-analyst --debug > /tmp/sa.log 2>&1; echo "exit=$? (124 = still running)"
grep -E 'Traceback|^[A-Za-z]*Error' /tmp/sa.log | sort | uniq -c || true
echo "kernel workspace updates: $(grep -c 'Workspace updated' /tmp/sa.log)"
echo "### purge python3-tree-sitter (wheel2deb maintainer scripts)"
apt-get purge -y python3-tree-sitter python3-pyqt-code-editor > /tmp/purge.log 2>&1; echo "purge exit=$?"
for f in $(ls /usr/lib/python3/dist-packages/ | grep -i -E "tree_sitter|pyqt_code"); do echo "left: $f ($(dpkg -S /usr/lib/python3/dist-packages/$f 2>/dev/null | cut -d: -f1))"; done
