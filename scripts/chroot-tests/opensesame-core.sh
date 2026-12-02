#!/bin/sh
set -u
export DEBIAN_FRONTEND=noninteractive HOME=/root LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen SDL_VIDEODRIVER=dummy
echo "### apt-get install: 11 local debs + pygame, pytest, imageio, imageio-ffmpeg, PyQt5 (no Recommends)"
apt-get install -y --no-install-recommends /tmp/debs/*.deb python3-pygame python3-pytest python3-imageio python3-imageio-ffmpeg python3-pyqt5 > /tmp/apt.log 2>&1; echo "apt exit=$?"; grep -E '^E:|unmet|Depends:' /tmp/apt.log | head
echo "packages installed in total: $(dpkg-query -W | wc -l); python3-opensesame: $(dpkg-query -W -f='${Version}' python3-opensesame)"
echo "### QT_API with python3-pyqt5 installed"
python3 -I -c "import qtpy; print('qtpy alone picks:', qtpy.API_NAME)"
python3 -I -c "import libqtopensesame.__main__, qtpy, os; print('after libqtopensesame.__main__:', qtpy.API_NAME, '| QT_API =', os.environ.get('QT_API'))"
python3 -I -c "import distutils.version; print('distutils from', distutils.version.__file__)"
echo "### upstream test suite (tests/basic, headless, gui) against the installed package"
cd /tmp/ostests && timeout 1200 python3 -m pytest tests -q -p no:cacheprovider -rfE -W ignore::DeprecationWarning --deselect tests/basic/test_translations.py > /tmp/pytest.log 2>&1; echo "pytest exit=$?"
grep -v -E '^qt\.' /tmp/pytest.log | grep -E 'passed|failed|error|^FAILED|^ERROR|^E ' | tail -25
echo "### test_translations, from dist-packages (it reads libqtopensesame/resources relative to the working directory)"
cd /usr/lib/python3/dist-packages && timeout 300 python3 -m pytest /tmp/ostests/tests/basic/test_translations.py -q -p no:cacheprovider -rfE > /tmp/pytest2.log 2>&1; echo "pytest exit=$?"
grep -E 'passed|failed|error|^FAILED|^E ' /tmp/pytest2.log | tail -8
echo "### opensesame, 45 s offscreen"
cd /tmp && timeout -k 10 -s TERM 45 opensesame > /tmp/os.log 2>&1; echo "opensesame exit=$? (124 = still running after 45 s)"
grep -v -E '^qt\.|propagateSizeHints' /tmp/os.log | grep -E 'Traceback|Error|error|Exception|WARNING|Warning' | sed 's/[0-9]\{4,\}/N/g' | sort | uniq -c | sort -rn | head -15
echo "log lines: $(wc -l < /tmp/os.log)"; grep -v -E '^qt\.|propagateSizeHints' /tmp/os.log | tail -12
echo "### opensesamerun is left out of the package (no-opensesamerun.patch)"
if command -v opensesamerun >/dev/null 2>&1; then echo "opensesamerun present: $(command -v opensesamerun)"; else echo "opensesamerun: not installed (as intended)"; fi
