#!/bin/bash
# Fast checks (seconds each). Run from src/: sim/run_checks.sh
#   sd     obe_sd alone: the SD commands of BootLoad / Kernel, read / write on a synthetic image
#   video  tb_soc: a pattern in the frame memory, the video output frame = the RAM frame (~7 s)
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
