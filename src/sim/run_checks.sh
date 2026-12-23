#!/bin/bash
# Fast checks (seconds each). Run from src/: sim/run_checks.sh
#   sd     obe_sd alone: the SD commands of BootLoad / Kernel, read / write on a synthetic image
#   video  tb_soc: a pattern in the frame memory, the video output frame = the RAM frame (~4 s)
#   reset  tb_oberon (Ф0 model) on wirth-2018.dsk: warm reset = no disk load, cold reset = BootLoad again (~3 s)
set -e
cd "$(dirname "$0")/.."
mkdir -p sim/build/checks
OBJ=sim/build/obj_sd
if [ ! -x $OBJ/Vobe_sd ] || [ -n "$(find rtl/karabas/obe_sd.v sim/test_sd.cpp sim/sdhost.h -newer $OBJ/Vobe_sd)" ]; then
	verilator --cc --exe --build -O2 -j 3 --top-module obe_sd -Wno-fatal -Wno-WIDTH -Mdir $OBJ \
		rtl/karabas/obe_sd.v $PWD/sim/test_sd.cpp > sim/build/verilator_sd.log 2>&1 || { tail -20 sim/build/verilator_sd.log; exit 1; }
fi
echo "== sd"; $OBJ/Vobe_sd
echo "== video"
D=sim/build/checks
sim/run_sim.sh --model soc --ms 55 --pattern --video-ms 22 --frame-ms 54 --out $D > $D/video.log
python3 -I sim/check_video.py $D/video_00022.pgm $D/frame_00054.pgm
echo "== reset"
IMG=$HOME/Documents/Projects/Retrocomp/ZX-Spectrum/karabas-files/karabas-sd-oberon/wirth-2018.dsk
sim/run_sim.sh --model orig --img "$IMG" --ms 90 --reset 30,50:cold --out $D > $D/reset.log
python3 -I - $D/reset.log <<'PY'
import re, sys
ev = [l.split('] ')[1].strip() for l in open(sys.argv[1]) if l.startswith('[')]
i = ev.index('warm reset'); j = ev.index('cold reset')
warm = [e for e in ev[i + 1:j] if e != 'LEDs 00']   # the LEDs are 0 during the reset
cold = [e for e in ev[j + 1:] if e != 'LEDs 00']
ok_w = warm == ['LEDs 84']
ok_c = cold[:3] == ['LEDs 80', 'LEDs 82', 'LEDs 84']
print(('ok  ' if ok_w else 'FAIL') + ' warm reset: no disk load', warm)
print(('ok  ' if ok_c else 'FAIL') + ' cold reset: BootLoad loads the disk', cold[:3])
print('PASS' if ok_w and ok_c else 'FAIL'); sys.exit(0 if ok_w and ok_c else 1)
PY
