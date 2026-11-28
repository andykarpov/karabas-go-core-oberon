#!/bin/bash
# Models of Ф0 (tb_oberon: ideal 32-bit RAM, timing by clocks per CPU clock) and Ф1 (soc: tb_soc =
# obe_soc + obe_sram + obe_video on an SRAM model). Builds once, then runs. Run from src/:
#   sim/run_sim.sh [--model orig|sram75|soc] [options of sim_oberon.cpp / sim_soc.cpp (soc)]
# orig: the 25 MHz original on a 32-bit RAM (clk 50 MHz, every CPU clock 2 clk);
# sram75: our 16-bit SRAM at 75 MHz as mm_sram (a CPU clock with a RAM read 6 clk: address, 2 + 2
# halfwords, the word through the CPU; a write 7; else 3: PROM / I/O data a clock after the address).
set -e
cd "$(dirname "$0")/.."
MODEL=orig
if [ "$1" = "--model" ]; then MODEL=$2; shift 2; fi
case $MODEL in
	orig) P="-GCLK_KHZ=50000 -GRD_CLKS=2 -GWR_CLKS=2 -GELSE_CLKS=2"; K=50000;;
	sram75) P="-GCLK_KHZ=75000 -GRD_CLKS=6 -GWR_CLKS=7 -GELSE_CLKS=3"; K=75000;;
	soc) P="--savable"; K=75000;;
	*) echo "unknown model $MODEL"; exit 2;;
esac
OBJ=sim/build/obj_$MODEL
TOP=tb_oberon; CPP=sim/sim_oberon.cpp; EXTRA=
if [ $MODEL = soc ]; then TOP=tb_soc; CPP=sim/sim_soc.cpp; EXTRA="rtl/karabas/obe_input.v rtl/karabas/obe_sram.v rtl/karabas/obe_video.v"; fi
SRC="sim/$TOP.v $EXTRA rtl/karabas/obe_soc.v rtl/karabas/obe_sd.v sim/models/RAM16X1D.v
 rtl/oberon/RISC5.v rtl/oberon/Registers.v rtl/oberon/LeftShifter.v rtl/oberon/RightShifter.v
 rtl/oberon/Multiplier.v rtl/oberon/Divider.v rtl/oberon/FPAdder.v rtl/oberon/FPMultiplier.v
 rtl/oberon/FPDivider.v rtl/oberon/PROM.v"
if [ ! -x $OBJ/V$TOP ] || [ -n "$(find $SRC $CPP sim/sdhost.h -newer $OBJ/V$TOP)" ]; then
	verilator --cc --exe --build -O3 -j 3 --top-module $TOP $P -CFLAGS "-O2 -DCLK_KHZ=$K" -MAKEFLAGS OPT_FAST=-O2 \
		-Wno-fatal -Wno-WIDTH -Wno-CASEINCOMPLETE -Wno-PINMISSING -Wno-MULTIDRIVEN \
		-Mdir $OBJ $SRC $PWD/$CPP > sim/build/verilator_$MODEL.log 2>&1 || { tail -30 sim/build/verilator_$MODEL.log; exit 1; }
fi
exec $OBJ/V$TOP "$@"
