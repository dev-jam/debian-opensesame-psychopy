#!/bin/sh
# Copyright (C) 2026 Bob Rosbag <mail@bobrosbag.nl>
# SPDX-License-Identifier: GPL-3.0-or-later
#
# make-test-experiment.sh - write the step 5 test experiments into a
# directory: step5.osexp and step5-osweb.osexp (plain-text scripts; OpenSesame
# finds the media next to them), beep.wav (880 Hz, 0.5 s) and test.mp4 (3 s
# test picture with a 440 Hz tone), both made with ffmpeg.
#
# Usage: scripts/step5/make-test-experiment.sh <dir>
#
# step5.osexp uses the psycho backend and runs, each after a key press:
#   1. a synth item (440 Hz, 0.5 s) and a sampler item (beep.wav), which go
#      through PsychoPy's sounddevice backend (psychopy-sound-backend.patch);
#   2. a coroutines item with a psychopy_gratingstim item: a drifting Gabor
#      patch for 3 s (opensesame-plugin-psychopy; "Update every" 0 ms, i.e.
#      every frame: the item's default, -1, never updates, so the patch
#      would stand still);
#   3. a media_player_mpy item: test.mp4 with its sound (media player plugin,
#      mediadecoder, MoviePy, sounddevice).
# With "Back-end" set to legacy in the general properties, step 2 is skipped
# (run-if canvas_backend == 'psycho'; the Gabor item needs PsychoPy).
#
# step5-osweb.osexp is for the browser (OSWeb panel, "test in external
# browser"): a sketchpad, a sampler (beep.wav), an inline_javascript item that
# sets a variable in its prepare phase (a sequence prepares all its items
# before it runs them, so the next sketchpad needs it then), and a sketchpad
# that shows it; only items OSWeb supports.
# It is a .tar.gz with beep.wav in its file pool, since OSWeb takes its files
# from there.

set -eu
[ $# -eq 1 ] || { sed -n '5,30p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
dir=$1
mkdir -p "$dir"
ffmpeg -loglevel error -y -f lavfi -i sine=frequency=880:sample_rate=48000:duration=0.5 "$dir/beep.wav"
ffmpeg -loglevel error -y -f lavfi -i testsrc=size=640x480:rate=25 -f lavfi -i sine=frequency=440:sample_rate=48000 \
    -t 3 -c:v libx264 -pix_fmt yuv420p -c:a aac "$dir/test.mp4"
cat > "$dir/step5.osexp" <<'EOF'
---
API: 3
OpenSesame: 4.1.24
Platform: posix
---
set width 1024
set height 768
set title "Step 5: psycho backend, sound, video and PsychoPy items"
set subject_nr 0
set start experiment
set canvas_backend psycho
set background black
set foreground white

define sequence experiment
	set flush_keyboard yes
	run intro True
	run synth_beep True
	run sampler_beep True
	run before_gabor "canvas_backend == 'psycho'"
	run gabor "canvas_backend == 'psycho'"
	run before_video True
	run video True
	run done True
	run log True

define sketchpad intro
	set duration keypress
	draw textline center=1 color=white font_size=24 html=yes show_if=True text="Step 5 test.<br />After a key press: a 440 Hz tone (synth), then an 880 Hz beep (sampler)." x=0 y=0 z_index=0

define synth synth_beep
	set freq 440
	set length 500
	set osc sine
	set volume 1.0
	set duration sound

define sampler sampler_beep
	set sample "beep.wav"
	set volume 1.0
	set duration sound

define sketchpad before_gabor
	set duration keypress
	draw textline center=1 color=white font_size=24 html=yes show_if=True text="Did you hear two tones?<br />Next: a drifting Gabor patch for 3 s (psychopy_gratingstim)." x=0 y=0 z_index=0

define coroutines gabor
	set duration 3000
	set flush_keyboard yes
	set description "Shows the Gabor patch for 3 s"
	run grating end=3000 runif=True start=0

define psychopy_gratingstim grating
	set framerate 0
	set interpretation python
	set tex "'sin'"
	set mask "'gauss'"
	set xsize 256
	set ysize 256
	set sf 0.02
	set phase "clock.time() / 1000"
	set objectname gratingstim

define sketchpad before_video
	set duration keypress
	draw textline center=1 color=white font_size=24 html=yes show_if=True text="Next: a 3 s test video with a 440 Hz tone (media_player_mpy)." x=0 y=0 z_index=0

define media_player_mpy video
	set video_src "test.mp4"
	set playaudio yes
	set soundrenderer sounddevice
	set loop no
	set resizeVideo yes
	set event_handler_trigger "on keypress"
	set duration sound

define sketchpad done
	set duration keypress
	draw textline center=1 color=white font_size=24 html=yes show_if=True text="Done. Press a key to end the experiment." x=0 y=0 z_index=0

define logger log
	set auto_log yes
EOF
cat > "$dir/step5-osweb.osexp" <<'EOF'
---
API: 3
OpenSesame: 4.1.24
Platform: posix
---
set width 1024
set height 768
set title "Step 5: OSWeb in the browser"
set subject_nr 0
set start experiment
set canvas_backend osweb
set background black
set foreground white

define sequence experiment
	set flush_keyboard yes
	run intro True
	run sampler_beep True
	run js_check True
	run result True
	run log True

define sketchpad intro
	set duration keypress
	draw textline center=1 color=white font_size=24 html=yes show_if=True text="Step 5 in the browser (OSWeb).<br />After a key press: an 880 Hz beep (sampler)." x=0 y=0 z_index=0

define sampler sampler_beep
	set sample "beep.wav"
	set volume 1.0
	set duration sound

define inline_javascript js_check
	set description "Sets js_ok, which the next sketchpad shows"
	___prepare__
	vars.js_ok = 'yes'
	__end__
	___run__
	console.log('step5: inline_javascript ran')
	__end__

define sketchpad result
	set duration keypress
	draw textline center=1 color=white font_size=24 html=yes show_if=True text="Did you hear the beep?<br />JavaScript ran: {js_ok}<br />Press a key to end." x=0 y=0 z_index=0

define logger log
	set auto_log yes
EOF
# OSWeb exports only the files in the experiment's file pool, not the files
# next to it, so step5-osweb.osexp is written the way OpenSesame saves an
# experiment with a pool: a .tar.gz with script.opensesame and pool/.
tmp=$(mktemp -d)
mv "$dir/step5-osweb.osexp" "$tmp/script.opensesame"
mkdir "$tmp/pool"
cp "$dir/beep.wav" "$tmp/pool/"
tar -czf "$dir/step5-osweb.osexp" -C "$tmp" script.opensesame pool
rm -rf "${tmp:?}"
echo "written: $dir/step5.osexp, $dir/step5-osweb.osexp (beep.wav in its pool), $dir/beep.wav, $dir/test.mp4"
