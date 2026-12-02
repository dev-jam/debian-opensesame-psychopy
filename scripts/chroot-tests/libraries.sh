#!/bin/sh
set -u
export DEBIAN_FRONTEND=noninteractive HOME=/root LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen QT_API=pyqt6
echo "### apt-get install (no Recommends) + python3-pyqt6 python3-pandas"
apt-get install -y --no-install-recommends /tmp/debs/*.deb python3-pyqt6 python3-pandas > /tmp/apt.log 2>&1; echo "apt exit=$?"
dpkg-query -W -f='${db:Status-Abbrev} ${Package} ${Version}\n' python3-fileinspector python3-qnotifications python3-datamatrix python3-fastnumbers python3-pseudorandom python3-qdatamatrix
echo "### python checks"
python3 -I -W error::UserWarning - <<'PY'
import fileinspector
print("fileinspector:", fileinspector.determine_type('stim.png'), fileinspector.determine_category('image/png'))
from datamatrix import DataMatrix, operations as ops, convert as cnv   # -W error: fails if the fastnumbers warning appears
dm = DataMatrix(length=4); dm.x = '1', '2.5', 'a', ''; dm.y = 3, 1, 2, 4
print("datamatrix auto_type:", [type(c).__name__ for c in ops.auto_type(dm).columns[0:1]], ops.auto_type(dm).x.__class__.__name__)
print("datamatrix from_pandas:", cnv.from_pandas(cnv.to_pandas(dm)).y.mean)
print("datamatrix sort:", list(ops.sort(dm, by=dm.y).y))
from pseudorandom import Enforce, MaxRep
dm2 = DataMatrix(length=12); dm2.c = ['a', 'b', 'c'] * 4
ef = Enforce(ops.shuffle(dm2)); ef.add_constraint(MaxRep, cols=[dm2.c], maxrep=1); out = ef.enforce()
print("pseudorandom MaxRep=1 ok:", all(out.c[i] != out.c[i + 1] for i in range(11)))
from qtpy.QtWidgets import QApplication, QWidget
app = QApplication([])
from qdatamatrix import QDataMatrix
w = QDataMatrix(dm); print("qdatamatrix widget:", type(w).__name__, w.dm.x[1])
from QNotifications import QNotificationArea
parent = QWidget(); parent.resize(400, 300); area = QNotificationArea(parent)
area.display(u"hello", u"primary", 500); app.processEvents(); print("QNotifications display: ok")
PY
echo "python exit=$?"
echo "### purge python3-fastnumbers (wheel2deb maintainer scripts)"
apt-get purge -y python3-fastnumbers > /tmp/purge.log 2>&1; echo "purge exit=$?"
ls -d /usr/lib/python3/dist-packages/fastnumbers* /usr/lib/python3/dist-packages/cpp 2>/dev/null || echo "nothing of fastnumbers left"
python3 -I -c "import datamatrix" 2>&1 | grep -o 'Install fastnumbers for better performance' | head -1
