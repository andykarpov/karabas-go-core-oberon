# Project Oberon core (Karabas Go / Mini / Mini G)
#   make risc5-xst      RISC5 (with FPU) alone, -iobuf NO: size / Fmax
#   make risc5-report   LUT / FF / RAMB16 / DSP48 / Fmax of risc5.syr
ISE_SETTINGS ?= /opt/Xilinx/14.7/ISE_DS/settings64.sh
XIL = source $(ISE_SETTINGS) > /dev/null; nice -n 19
SHELL = /bin/bash
.SHELLFLAGS = -e -o pipefail -c

prj_src = $(shell sed -n 's/^[a-z]* work "\(.*\)"/\1/p' $(1) 2>/dev/null)

risc5.ngc: risc5.prj risc5.xst $(call prj_src,risc5.prj)
	mkdir -p xst/projnav.tmp
	$(XIL) xst -intstyle ise -ifn risc5.xst -ofn risc5.syr

risc5-xst: risc5.ngc

risc5-report:
	@sed -n '/Device utilization summary/,/Partition Resource Summary/p' risc5.syr | grep -E "Number of (Slice Registers|Slice LUTs|Block RAM/FIFO|DSP48)"
	@grep -E "Minimum period" risc5.syr | sort -u | head -3

.PHONY: risc5-xst risc5-report
