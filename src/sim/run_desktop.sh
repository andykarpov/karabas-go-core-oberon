#!/bin/bash
# The desktop check (~50 s, run it after changes of the RTL; not part of run_checks.sh): from the snapshot
# of the booted desktop (made here if missing: ~1 min, again after any RTL change of the model), a left
# click into System.Log, typing "System.CopyFiles System.Tool => Test.Tool ~", a middle click on it:
# the keyboard, the mouse and a file written on the image (sim/scripts/copyfile.txt).
# Run from src/: sim/run_desktop.sh [image]   (default ~/Documents/Projects/Retrocomp/ZX-Spectrum/karabas-files/karabas-sd-oberon/wirth-2018.dsk)
set -e
cd "$(dirname "$0")/.."
IMG=${1:-$HOME/Documents/Projects/Retrocomp/ZX-Spectrum/karabas-files/karabas-sd-oberon/wirth-2018.dsk}
D=sim/build/desk
mkdir -p $D
sim/run_sim.sh --model soc --ms 0 > /dev/null   # (re)build
if [ ! -f $D/boot.sav ] || [ sim/build/obj_soc/Vtb_soc -nt $D/boot.sav ]; then
	echo "== snapshot (~1 min)"
	sim/run_sim.sh --model soc --img "$IMG" --ms 1200 --save $D/boot.sav@1100 --out $D > $D/boot.log
	grep -q "LEDs 20" $D/boot.log || { echo "FAIL: no desktop (LEDs 20) before 1100 ms"; exit 1; }
fi
echo "== desktop"
sim/run_sim.sh --model soc --img "$IMG" --restore $D/boot.sav --script sim/scripts/copyfile.txt --ms 1570 --out $D > $D/desktop.log
python3 -I sim/check_desktop.py $D/after.pgm sim/ref/copyfile_log.png $D/desktop.log
