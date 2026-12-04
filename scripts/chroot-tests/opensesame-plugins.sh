#!/bin/sh
# Runs inside a fresh trixie chroot (see run.sh; use run.sh --lab, since
# python3-sounddevice is only in dev-jam). Tests python3-mediadecoder,
# python3-opensesame-plugin-media-player-mpy,
# python3-opensesame-extension-osweb, python3-opensesame-plugin-psychopy,
# python3-expyriment (OpenSesame's xpyriment backend) and python3-pygaze,
# installed from /tmp/debs (every deb in build/: opensesame-core's closure,
# psychopy, these packages and the python3-esprima backport):
#   1. mediadecoder decodes a 2 s test video made with ffmpeg (video
#      frames and audio chunks counted; the audio goes to a sink, not a
#      sound card);
#   2. the media player plugin and its handlers import (the PsychoPy
#      handler only with psychopy, which comes with the PsychoPy plugin);
#   3. a headless experiment (legacy backend, SDL dummy driver) with a
#      media_player_mpy item plays the video;
#   3b. the same experiment with the psycho backend under Xvfb, without
#      sound (the video through the PsychoPy handler, pyglet2-gl.patch);
#   3c. an experiment with the xpyriment backend (python3-expyriment):
#      sketchpad elements, a canvas with polygon, rich text, Gabor and noise
#      patch (the pygame window's colours counted), keyboard and mouse with
#      a timeout, the video, the logger; window, no OpenGL, SDL dummy driver;
#   3d. the same in fullscreen with OpenGL under Xvfb (Expyriment's default
#      mode in OpenSesame, and the media player's Expyriment handler);
#   4. osweb's upstream tests run against the installed package (the third
#      argument of run.sh must be the unpacked opensesame-extension-osweb
#      orig, for tests/ and test-data/), without the two that need a JATOS
#      server and test_oswebwriter, which expects metapensiero.pj's output;
#   4b. that test's experiment, with conditions stored as multi-line
#      blocks, converts to JavaScript (py2js-strip.patch);
#   5. osweb exports the experiment of step 3 as a stand-alone HTML file;
#   6. OpenSesame's plugin manager finds the new items, and the PsychoPy
#      plugin's modules import;
#   7. opensesame-core's psycho sampler sets up PsychoPy's own sounddevice
#      backend (psychopy-sound-backend.patch); sounddevice's output stream
#      is replaced by a dummy, so this tests the glue, not real output;
#   8. every module of pygaze and of its OpenSesame items is imported,
#      under Xvfb (pygaze's PsychoPy modules import psychopy.visual, which
#      needs a display); a module that fails for a known reason (a vendor
#      library that is not in Debian, Windows-only code, an upstream bug or
#      retired module) is marked "expected", any other failure "UNEXPECTED";
#   8b. a headless experiment (legacy backend) runs the six PyGaze items
#      with the "Simple dummy" tracker (pygaze's dumbdummy: every call
#      returns at once and prints what a real tracker would have done). As
#      in a real experiment, pygaze_init is in the main sequence and the
#      other items in a loop: drift_correct and wait look up the tracker in
#      their prepare phase, and a sequence prepares all its items before it
#      runs the first one.
set -u
export DEBIAN_FRONTEND=noninteractive HOME=/root LANG=C.UTF-8 QT_QPA_PLATFORM=offscreen SDL_VIDEODRIVER=dummy
if ls /tmp/debs/*.deb >/dev/null 2>&1; then
    echo "### apt-get install: the local debs + pygame, pytest (no Recommends)"
    apt-get install -y --no-install-recommends /tmp/debs/*.deb python3-pygame python3-pytest > /tmp/apt.log 2>&1; echo "apt exit=$?"
else
    # No local debs: the packages came from the repository before (repo-install.sh).
    echo "### no local debs: apt-get install pygame, pytest (no Recommends)"
    apt-get install -y --no-install-recommends python3-pygame python3-pytest > /tmp/apt.log 2>&1; echo "apt exit=$?"
fi
grep -E '^E:|unmet|Depends:' /tmp/apt.log | head
apt-get install -y --no-install-recommends python3-sounddevice > /tmp/apt-sd.log 2>&1; echo "apt python3-sounddevice exit=$? (needs dev-jam, run.sh --lab)"
echo "packages installed in total: $(dpkg-query -W | wc -l)"
echo "versions: $(dpkg-query -W -f='${Package} ${Version}; ' python3-mediadecoder python3-opensesame-plugin-media-player-mpy python3-opensesame-extension-osweb python3-opensesame-plugin-psychopy python3-esprima python3-moviepy python3-sounddevice psychopy python3-opensesame python3-expyriment python3-pygaze 2>/dev/null)"

W=/tmp/plugintest; mkdir -p $W; cd $W || exit 1
ffmpeg -loglevel error -y -f lavfi -i testsrc=size=320x240:rate=25 -f lavfi -i sine=frequency=440:sample_rate=44100 \
    -t 2 -c:v libx264 -pix_fmt yuv420p -c:a aac test.mp4; echo "ffmpeg exit=$? ($(stat -c %s test.mp4 2>/dev/null) bytes)"

echo "### 1. mediadecoder: decode the 2 s test video (50 frames at 25 fps)"
cat > decode.py <<'EOF'
import os, queue, sys, threading, time
import mediadecoder, moviepy
from mediadecoder.soundrenderers import _base
print("moviepy", moviepy.__version__, "| mediadecoder", mediadecoder.__version__)
d = mediadecoder.Decoder(play_audio=True)
d.loop = False
print("load_media:", d.load_media(sys.argv[1]), "| duration", d.duration, "| fps", d.fps)
frames = []
d.set_videoframerender_callback(lambda f: frames.append(f.shape))
class Sink(_base.SoundRenderer):
    def __init__(self, audioformat, queue=None):
        self.chunks = 0
        self._queue = None
    def start(self):
        def run():
            while True:
                try:
                    self.queue.get(timeout=1)
                except queue.Empty:
                    return
                self.chunks += 1
        threading.Thread(target=run, daemon=True).start()
    def close_stream(self):
        pass
sink = Sink(d.audioformat)
d.set_audiorenderer(sink)
sink.start()
d.play()
t0 = time.time()
while d.status != mediadecoder.EOS and time.time() - t0 < 10:
    time.sleep(0.05)
time.sleep(1)
print("video frames:", len(frames), frames[:1], "| audio chunks:", sink.chunks, "| end of stream:", d.status == mediadecoder.EOS)
os._exit(0)
EOF
# -u: decode.py ends with os._exit() (mediadecoder's threads would keep it
# alive), which drops buffered output (2026-11-27: step 1 printed nothing).
timeout 60 python3 -I -u decode.py test.mp4 > decode.log 2>&1; echo "exit=$?"
grep -v -E "^\{'video_found|^/usr/bin/ffmpeg" decode.log | tail -8

echo "### 2. media_player_mpy: import the plugin and its handlers"
timeout 60 python3 -I -c "
from qtpy.QtWidgets import QApplication
app = QApplication([])
from opensesame_plugins.media_player_mpy.media_player_mpy import media_player_mpy, handlers
print('item classes:', [c for c in dir(media_player_mpy) if c.endswith('MediaPlayerMpy')])
print('handlers:', handlers.__all__)
from mediadecoder.soundrenderers import __dict__ as r
print('sound renderer classes (each imports its library only when used):', sorted(k for k in r if k.startswith('Soundrenderer')))
import importlib.util as u
print('sound libraries installed:', [m for m in ('sounddevice', 'pyaudio', 'pygame') if u.find_spec(m)])
" 2>&1 | grep -v -E '^qt\.|pygame (2|community)|Hello from'

echo "### 3. headless experiment with a media_player_mpy item (legacy backend)"
cat > media.osexp <<'EOF'
---
API: 3
OpenSesame: 4.1.24
Platform: posix
---
set width 640
set height 480
set canvas_backend legacy
set start experiment
set title "media_player_mpy test"
set subject_nr 0
set fullscreen no

define sequence experiment
	run video True
	run log True

define media_player_mpy video
	set video_src "test.mp4"
	set playaudio no
	set soundrenderer sounddevice
	set loop no
	set resizeVideo yes
	set event_handler_trigger "on keypress"
	set duration sound
	set description "Plays the 2 s test video"

define logger log
	set auto_log yes
EOF
cat > run.py <<'EOF'
import os, sys, time
from libopensesame.experiment import experiment
d = sys.argv[1]
e = experiment(logfile=os.path.join(d, "out.csv"), experiment_path=d,
               string=open(os.path.join(d, "media.osexp")).read())
t0 = time.time()
e.run()
print("experiment ran in %.1f s (the video lasts 2 s)" % (time.time() - t0))
rows = open(os.path.join(d, "out.csv")).read().splitlines()
print("log file: %d lines, count_video in the header: %s" % (len(rows), '"count_video"' in rows[0]))
EOF
timeout 120 python3 -I run.py $W > run.log 2>&1; echo "exit=$?"
grep -E 'experiment (started|finished)|ran in|log file|Traceback|Error|Exception' run.log | grep -v 'failed to initialize mixer' | sed 's/^\[[^]]*\]//' | head -12

echo "### 3b. the same experiment with the psycho backend, under Xvfb (pyglet2-gl.patch)"
apt-get install -y --no-install-recommends xvfb xauth > /tmp/apt-x.log 2>&1; echo "apt xvfb exit=$?"
# What the video shows: PsychoPy's Window.flip() is wrapped so that, on every
# tenth flip, the back buffer (the frame just drawn) is read before the swap,
# and the largest number of distinct colours (8 levels per channel) is kept:
# the test picture has dozens, a uniform or grey area on a background one or
# two (2026-11-27: media player 0+devjam2 showed a grey area on hypno;
# psychopy-frame-state.patch). Reading the front buffer after the swap gave a
# uniform image under Xvfb even when hypno showed the picture.
sed 's/^set canvas_backend legacy$/set canvas_backend psycho/' media.osexp > media-psycho.osexp
cat > run-psycho.py <<'EOF'
import os, sys, time
import numpy as np
from psychopy import visual
stats = {'flips': 0, 'colours': 0}
_flip = visual.Window.flip
def flip(self, *args, **kwargs):
    stats['flips'] += 1
    if stats['flips'] % 10 == 0:
        img = np.asarray(self._getFrame(buffer='back').convert('RGB'), dtype=np.uint8)
        q = (img[::4, ::4] >> 5).reshape(-1, 3)
        stats['colours'] = max(stats['colours'], len(np.unique(q, axis=0)))
    return _flip(self, *args, **kwargs)
visual.Window.flip = flip
from libopensesame.experiment import experiment
d = sys.argv[1]
e = experiment(logfile=os.path.join(d, "out-psycho.csv"), experiment_path=d,
               string=open(os.path.join(d, "media-psycho.osexp")).read())
t0 = time.time()
e.run()
print("experiment ran in %.1f s (the video lasts 2 s)" % (time.time() - t0))
print("back buffer before the flips: %d flips, at most %d distinct colours -> %s" % (
    stats['flips'], stats['colours'], "test picture seen" if stats['colours'] > 10 else "NO PICTURE"))
EOF
grep -c '^set canvas_backend psycho$' media-psycho.osexp >/dev/null || echo "  (sed did not switch the backend)"
timeout 180 xvfb-run -a -s '-screen 0 1280x1024x24 -nolisten tcp' python3 -I run-psycho.py $W > run-psycho.log 2>&1; echo "exit=$?"
grep -E 'experiment (started|finished)|ran in|back buffer|Traceback|Error|Exception' run-psycho.log | grep -v 'failed to initialize mixer' | sed 's/^\[[^]]*\]//' | head -12

echo "### 3c. xpyriment backend (python3-expyriment): canvas elements, keyboard, mouse, video (window, no OpenGL, SDL dummy driver)"
cat > xpy.osexp <<'EOF'
---
API: 3
OpenSesame: 4.1.24
Platform: posix
---
set width 640
set height 480
set canvas_backend xpyriment
set expyriment_opengl no
set start experiment
set title "xpyriment backend test"
set subject_nr 0
set fullscreen no

define sequence experiment
	run sp True
	run canvas_test True
	run video True
	run log True

define sketchpad sp
	set duration 50
	draw rect x=-250 y=-180 w=100 h=80 fill=1 color=red
	draw circle x=0 y=0 r=50 color=white
	draw ellipse x=100 y=100 w=80 h=40 color=green
	draw line x1=-300 y1=0 x2=300 y2=0 color=white penwidth=2
	draw arrow x1=0 y1=-100 x2=100 y2=-100 color=yellow
	draw fixdot x=0 y=0 color=white style=default
	draw textline x=0 y=150 text="Hello <b>xpyriment</b>" color=white
	draw gabor x=-150 y=100 orient=45 freq=0.05 env=gaussian size=96 stdev=12 phase=0 color1=white color2=black bgmode=avg
	draw noise x=150 y=-100 env=gaussian size=96 stdev=12 color1=white color2=black bgmode=avg

define inline_script canvas_test
	set _prepare ""
	___run__
	import pygame
	c = Canvas()
	c.polygon([(-50, 50), (50, 50), (0, -50)], fill=True, color='blue')
	c.text('<b>rich</b> <i>text</i>', y=180)
	c.gabor(-200, 0, orient=30, freq=.05)
	c.noise_patch(200, 0)
	c.show()
	if var.expyriment_opengl == 'yes':
	    print('XPY: OpenGL mode, no pixel check')
	else:
	    surf = pygame.display.get_surface()
	    arr = pygame.surfarray.array3d(surf)
	    ncol = len(set(map(tuple, (arr[::4, ::4].reshape(-1, 3) // 32).tolist())))
	    print('XPY: surface %dx%d, distinct colours %d -> %s' % (surf.get_width(), surf.get_height(), ncol, 'drawn' if ncol > 5 else 'NOTHING DRAWN'))
	kb = Keyboard(timeout=50)
	print('XPY: keyboard', kb.get_key())
	m = Mouse(timeout=50)
	print('XPY: mouse', m.get_click())
	print('XPY: expyriment', __import__('expyriment').__version__)
	__end__

define logger log
	set auto_log yes

define media_player_mpy video
	set video_src "test.mp4"
	set playaudio no
	set soundrenderer sounddevice
	set loop no
	set resizeVideo yes
	set event_handler_trigger "on keypress"
	set duration sound
EOF
cat > run-xpy.py <<'EOF'
import os, sys, time
from libopensesame.experiment import experiment
d, name = sys.argv[1], sys.argv[2]
e = experiment(logfile=os.path.join(d, name + ".csv"), experiment_path=d,
               string=open(os.path.join(d, name + ".osexp")).read())
t0 = time.time()
e.run()
print("XPY: experiment ran in %.1f s (the video lasts 2 s)" % (time.time() - t0))
rows = open(os.path.join(d, name + ".csv")).read().splitlines()
print("XPY: log file: %d lines, count_video in the header: %s" % (len(rows), '"count_video"' in rows[0]))
EOF
timeout 120 python3 -I run-xpy.py $W xpy > run-xpy.log 2>&1; echo "exit=$?"
grep -E 'XPY:|Traceback|Error|Exception' run-xpy.log | grep -v 'failed to initialize mixer' | sed 's/^\[[^]]*\]//' | head -12

echo "### 3d. the same with OpenGL, fullscreen, under Xvfb (Expyriment's OpenGL mode, the media player's Expyriment handler)"
sed -e 's/^set expyriment_opengl no$/set expyriment_opengl yes/' -e 's/^set fullscreen no$/set fullscreen yes/' xpy.osexp > xpy-gl.osexp
grep -c '^set expyriment_opengl yes$' xpy-gl.osexp >/dev/null || echo "  (sed did not switch OpenGL on)"
SDL_VIDEODRIVER=x11 timeout 180 xvfb-run -a -s '-screen 0 1280x1024x24 -nolisten tcp' python3 -I run-xpy.py $W xpy-gl > run-xpy-gl.log 2>&1; echo "exit=$?"
grep -E 'XPY:|Traceback|Error|Exception' run-xpy-gl.log | grep -v 'failed to initialize mixer' | sed 's/^\[[^]]*\]//' | head -12

echo "### 4. osweb upstream tests against the installed package"
mkdir -p /tmp/owt && cp -a /tmp/ostests/*/tests /tmp/ostests/*/test-data /tmp/owt/ 2>/dev/null
cd /tmp/owt && timeout 600 python3 -m pytest tests -q -p no:cacheprovider -rfE -W ignore::DeprecationWarning \
    --deselect tests/test_jatos.py::test_version_info --deselect tests/test_jatos.py::test_upload_conflict \
    --deselect tests/test_oswebwriter.py::OSWebWriterTestCase::test_rewriting > /tmp/owt.log 2>&1; echo "pytest exit=$?"
grep -E 'passed|failed|error|^FAILED|^ERROR|^E ' /tmp/owt.log | tail -10
python3 -I -c "import osweb; print('osweb from', osweb.__file__)"
echo "### 4b. osweb: multi-line conditions convert (py2js-strip.patch; upstream's test experiment)"
cd /tmp/owt && timeout 120 python3 -I -W ignore -c "
from libopensesame.experiment import Experiment
from osweb.oswebwriter import OSWebWriter
exp = Experiment(string=open('tests/data/oswebwriter.osexp').read())
s = OSWebWriter(exp, '/tmp/owt-out.osexp').script
print('converted:', [l.strip() for l in s.splitlines() if '===' in l and 'cursor_roi' in l])
print('expected: [\'vars.cursor_roi === \"\"\', \'cursor_roi === \"\"\']')
" 2>&1 | grep -v -E '^qt\.' | tail -4

echo "### 5. osweb: export the experiment as stand-alone HTML"
cd $W && timeout 120 python3 -I -c "
from libopensesame.experiment import Experiment
from osweb import convert
exp = Experiment(string=open('media.osexp').read(), experiment_path='.')
convert.exp_to_html(exp, 'index.html')
import os; print('index.html:', os.path.getsize('index.html'), 'bytes')
" 2>&1 | grep -v -E '^qt\.' | tail -5

echo "### 6. OpenSesame finds the new items; the PsychoPy plugin imports"
cd /tmp && timeout 120 python3 -I -W ignore -c "
from libopensesame.experiment import Experiment
pm = Experiment().plugin_manager
names = list(pm._plugins)
print(len(names), 'items; sub-packages:', sorted(p.__name__ for p in pm.sub_packages))
print('new items found:', [n for n in ('media_player_mpy', 'inline_html', 'inline_javascript', 'psychopy_gratingstim', 'psychopy_textstim') if n in names])
import psychopy
from opensesame_plugins.psychopy.psychopy_gratingstim.psychopy_gratingstim import PsychopyGratingstim
from opensesame_plugins.psychopy.psychopy_textstim.psychopy_textstim import PsychopyTextstim
print('psychopy', psychopy.__version__, '| PsychopyGratingstim and PsychopyTextstim import')
" 2>&1 | grep -v -E '^qt\.|pygame (2|community)|Hello from|avx2' | tail -5

echo "### 7. psycho backend sound (psychopy-sound-backend.patch), with a dummy output stream (no sound card here)"
cd /tmp && timeout 120 python3 -I -W ignore -c "
import sounddevice as sd
DEV = {'name': 'dummy', 'index': 0, 'hostapi': 0, 'max_input_channels': 0, 'max_output_channels': 2,
       'default_low_input_latency': 0.01, 'default_low_output_latency': 0.01,
       'default_high_input_latency': 0.1, 'default_high_output_latency': 0.1, 'default_samplerate': 48000.0}
API = {'name': 'ALSA', 'devices': [0], 'default_input_device': -1, 'default_output_device': 0}
class DummyStream:
    def __init__(self, **k):
        self.device = k.get('device', 0); self.latency = 0.01; self.cpu_load = 0.0
    def start(self): pass
    def stop(self): pass
    def close(self): pass
    def abort(self): pass
sd.OutputStream = DummyStream
sd.query_devices = lambda device=None, kind=None: dict(DEV) if (device is not None or kind is not None) else [dict(DEV)]
sd.query_hostapis = lambda index=None: dict(API) if index is not None else [dict(API)]
from libopensesame.oslogging import oslogger
oslogger.start('test')
from openexp._sampler import psycho
class V:
    def get(self, k, d=None): return d
class E: var = V()
psycho.Psycho.init_sound(E())
print('init_sound OK, backend:', psycho.Sound.resolveBackend().__name__)
import numpy as np
s = psycho.Sound(np.zeros((4800, 2)), sampleRate=48000, blockSize=256)
s.play(); a = s.isPlaying; s.stop()
print(type(s).__name__, '| isPlaying after play():', a, '| after stop():', s.isPlaying)
" 2>&1 | grep -v -E '^qt\.|pygame (2|community)|Hello from|avx2|INFO' | tail -4

echo "### 8. pygaze: import every module of pygaze and of opensesame_plugins.pygaze"
cat > /tmp/pygaze-walk.py <<'EOF'
import importlib, pkgutil
# (module, text in the error, why it is expected)
KNOWN = [
    ('pygaze._eyetracker.eyelinkgraphics', 'pylink', "SR Research's pylink, not in Debian"),
    ('pygaze._eyetracker.libeyelink', 'pylink', "SR Research's pylink, not in Debian"),
    ('pygaze._eyetracker.libtobii', 'tobii_research', "Tobii's tobii_research, not in Debian"),
    ('pygaze._eyetracker.libtobiilegacy', "'tobii'", "Tobii's legacy Analytics SDK, not in Debian"),
    ('pygaze._eyetracker.libtobiiglasses', "'tobiiglasses'", 'the external tobiiglasses package, not in Debian'),
    ('pygaze._eyetracker.tobiiglasses.tobiiglassescontroller', 'urllib2', 'upstream bug: Python 2 only, so Tobii Pro Glasses 2 does not work on Python 3'),
    ('pygaze._eyetracker.libtobiiglasses', 'urllib2', 'upstream bug: its bundled controller is Python 2 only'),
    ('pygaze._eyetracker.iViewXAPI', 'windll', 'Windows only (SMI iViewX DLL)'),
    ('pygaze._eyetracker.libsmi', 'windll', 'Windows only (SMI iViewX DLL)'),
    ('pygaze._eyetracker.eyelogic.ELApi', 'dll', 'Windows only (EyeLogic DLLs, left out of the deb)'),
    ('pygaze._eyetracker.libeyelogic', 'Could not import EyeLogicTracker', 'Windows only (EyeLogic DLLs, left out of the deb)'),
    ('pygaze._eyetracker.libalea', 'ALEAANIMATEDCALIBRATION', 'Windows only (Alea DLL); standalone, the default is missing too: defaults.py misspells it ALEAALEAANIMATEDCALIBRATION, pygaze_init sets it'),
    ('pygaze._eyetracker.opengaze', 'lxml', 'python3-lxml (a Recommends) not installed (OpenGaze only)'),
    ('pygaze._eyetracker.libopengaze', 'lxml', 'python3-lxml (a Recommends) not installed (OpenGaze only)'),
    ('pygaze.libgazecon', 'no longer supported', 'retired by upstream since PyGaze 0.7.0'),
]
ok, expected, unexpected = 0, [], []
for top in ('pygaze', 'opensesame_plugins.pygaze'):
    pkg = importlib.import_module(top)
    for m in pkgutil.walk_packages(pkg.__path__, top + '.'):
        try:
            importlib.import_module(m.name)
            ok += 1
        except BaseException as e:
            err = '%s: %s' % (type(e).__name__, e)
            why = [w for (name, text, w) in KNOWN if name == m.name and text in err]
            (expected if why else unexpected).append((m.name, err[:160], why[0] if why else ''))
print('PYGAZE: modules imported: %d; expected failures: %d; UNEXPECTED: %d' % (ok, len(expected), len(unexpected)))
for name, err, why in expected:
    print('  expected   %s (%s)' % (name, why))
for name, err, why in unexpected:
    print('  UNEXPECTED %s: %s' % (name, err))
import pygaze
print('PYGAZE: pygaze', pygaze.__version__, 'from', pygaze.__file__)
EOF
cd /tmp && timeout 180 xvfb-run -a -s '-screen 0 1280x1024x24 -nolisten tcp' python3 -I -W ignore /tmp/pygaze-walk.py > /tmp/pygaze-walk.log 2>&1; echo "exit=$?"
grep -E '^PYGAZE:|^  (expected|UNEXPECTED)|Traceback' /tmp/pygaze-walk.log

echo "### 8b. headless experiment with the six PyGaze items, Simple dummy tracker (legacy backend)"
cat > $W/pygaze.osexp <<'EOF'
---
API: 3
OpenSesame: 4.1.24
Platform: posix
---
set width 640
set height 480
set canvas_backend legacy
set start experiment
set title "PyGaze items test"
set subject_nr 0
set fullscreen no

define sequence experiment
	run init True
	run trials True

define loop trials
	set source table
	set source_file ""
	set repeat 1
	set order sequential
	set cycles 1
	set continuous no
	set break_if_on_first yes
	set break_if never
	setcycle 0 empty_column ""
	run trial

define sequence trial
	run drift True
	run start True
	run plog True
	run wait True
	run stop True
	run log True

define pygaze_init init
	set tracker_type "Simple dummy"
	set calibrate yes
	set calbeep no
	set _logfile automatic

define pygaze_drift_correct drift
	set xpos 0
	set ypos 0
	set fixation_triggered no
	set draw_target yes

define pygaze_start_recording start
	set status_msg "start_trial"

define pygaze_log plog
	set msg "pygaze_test_message"
	set auto_log no
	set throttle 2

define pygaze_wait wait
	set event "Saccade start"

define pygaze_stop_recording stop
	set status_msg "stop_trial"

define logger log
	set auto_log yes
EOF
cat > /tmp/run-pygaze.py <<'EOF'
import os, sys, time
from libopensesame.experiment import experiment
d = sys.argv[1]
e = experiment(logfile=os.path.join(d, "pygaze.csv"), experiment_path=d,
               string=open(os.path.join(d, "pygaze.osexp")).read())
t0 = time.time()
e.run()
print("PYGAZE: experiment ran in %.1f s" % (time.time() - t0))
rows = open(os.path.join(d, "pygaze.csv")).read().splitlines()
print("PYGAZE: log file: %d lines, count_stop in the header: %s" % (len(rows), '"count_stop"' in rows[0]))
EOF
cd $W && timeout 120 python3 -I /tmp/run-pygaze.py $W > run-pygaze.log 2>&1; rc=$?; echo "exit=$rc"
# dumbdummy prints "<time>\t<what a real tracker would have done>".
grep -E 'PYGAZE:|would|pygaze_test_message|Traceback|Error|Exception' run-pygaze.log | grep -v 'failed to initialize mixer' | sed 's/^\[[^]]*\]//' | head -16
[ "$rc" = 0 ] || { echo "--- last lines of run-pygaze.log:"; tail -n 15 run-pygaze.log; }
