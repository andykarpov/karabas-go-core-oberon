# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

A Project Oberon (Wirth / Gutknecht, Revised Edition 2013) workstation core for the Karabas Go, Mini and Mini G boards (Xilinx Spartan-6 XC6SLX25, ISE 14.7, XST): the RISC5 CPU with FPU, 1 MB of RAM in the board's 16-bit SRAM, a 1024 x 768 @ 60 monochrome display, keyboard and 3-button mouse from the firmware, the Oberon file system in an image file on SD through the firmware, RS-232 on the USB CDC.

Status: started 2026-11-28. Ф0 done (branch `f0-import`): ce in RISC5, `obe_soc` + `obe_sd`, the Verilator model boots the stock image to the desktop; speed with the 16-bit SRAM ~60 % (PLAN.md). Ф1 done (branch `f1-sim`): obe_sram / obe_video / obe_input, the model through the 16-bit SRAM boots to the desktop (44 % of the original at 75 MHz; 100 MHz to try in Ф2), keyboard / mouse / file write checked on the desktop. Ф2 (branch `f2-minig`): Mini G top, 92.86 MHz memory clock, timing met, works on the board (desktop, keyboard, mouse, file written to SD). Ф3 done: Go / Mini tops by `src/tools/mktops.py`, timing met on all boards (Mini: map cost table 3). RELEASED 26112801 (2026-11-28): GitHub release with `oberon.kg` + `oberon-disk.zip` (the disk image + LICENSE.ProjectOberon), karabas-go `cores.json` takes `src/oberon.kg` of master (karabas-go #78). Go / Mini never run on a board. A release = a new build in `src/oberon.kg` on master (synced within the hour). Docs, in Russian: `docs/PLAN.md` (survey, decisions, architecture, phases), `docs/BACKLOG.md`. Follow the phases; record a changed decision in PLAN.md. The repo is public (GitHub `andykarpov/karabas-go-core-oberon`, user 2026-11-28); our code is ISC (`LICENSE`).

Base: the Verilog and Oberon sources of people.inf.ethz.ch/wirth/ProjectOberon and projectoberon.net (`upstream/SOURCE.txt`), licence `LICENSE.ProjectOberon` (ISC-like: keep the notice in every copy). Imported files keep their content; changed lines are marked `karabas:`.

Key design point (PLAN.md): RISC5 expects a 32-bit memory answering in the same clock; our SRAM is 16-bit. The CPU runs with a clock enable from the SRAM controller (all its registers gated by `ce`), not with `stallX` wait states (under stall the fetch address is not held).

v1 runs the stock PROM and disk images unchanged: no change of the Oberon software in v1.

## Layout

- `src/rtl/oberon/`: imported RISC5 Verilog (ETH `SourcesVerilog` + OberonStation MousePM / VID60 / top as references), `prom.mem`.
- `src/rtl/karabas/`: `obe_soc.v` (RISC5Top without memory / video, ce domain), `obe_sd.v` (SD card at the SPI register level on the kg_l2_img block port).
- `src/Makefile`: `make risc5-xst` / `soc-xst` (+ `-report`): XST of RISC5 alone / obe_soc.
- `src/sim/`: `run_sim.sh [--model orig|sram75] --img <dsk> --ms N --frame-ms a,b --out dir` (Verilator, ~1.6 MHz; 1 s simulated ~35 s: ask before long runs), frames as PGM; `models/RAM16X1D.v` our own model. Images: `~/Documents/Projects/Retrocomp/ZX-Spectrum/karabas-files/karabas-sd-oberon/wirth-2018.dsk` (RISC.img without the first 0x80002 blocks).
- `src/rtl/karabas/`: also `obe_sram.v` (the 16-bit SRAM, ce of the CPU, video line bursts), `obe_video.v` (1024 x 768 @ 60, line buffer), `obe_input.v` (firmware keyboard / mouse to the Oberon registers).
- `src/sim/run_sim.sh --model soc` (tb_soc: the whole machine on an SRAM model, two clocks; `--save f@ms` / `--restore f` / `--script f` / `--pattern` / `--video-ms`), `run_checks.sh` (~5 s: sd, video), `run_desktop.sh` (~50 s from a snapshot of the booted desktop; the snapshot ~1.5 min, remade after a change of the model).
- `upstream/`: Oberon sources used as the hardware contract (BootLoad, Kernel, Input, Display), the original tops / ucf: reference only.

## Rules of the core

The rules of the other karabas-go cores apply: standard video timing with syncs always present, `FT_CLK_OUT` about 8 MHz on Mini / Mini G, Go `FDC_*` outputs 0 when unused, Mini / Mini G drive T3 (`FLASH_CS_N`) = 0, OSD switch index = item position unless `"index"`, an OSD value shows 10 characters at most, FL slots 0..7 only, Verilog-2001 for XST, imported code marked `karabas:`, F12 = reset.

- Ask the user before every check on the board and before using the HDMI capture; ask before a firmware flash.
- `karabas-go-modules` is shared with other sessions: change it only in a git worktree, PR there, then move the submodule.
- Tests and sims run in seconds; longer runs only after asking. Start builds / sims with `job run "<name>" -- <cmd>`.
- One branch per phase of `docs/PLAN.md`, one PR into master at its end.
- Heavy builds: Mini G only while working on one feature, all boards for a release; map with cost table 2 first; `nice -n 19`, one build at a time.
- No big disk images in git; test images locally in `~/Documents/Projects/Retrocomp/ZX-Spectrum/karabas-files/karabas-sd-oberon`.

## Memory

The Claude Code memory of this repo is shared with all karabas-go repos: `~/.claude/projects/<this project>/memory` is a symlink to `../karabas-go-notes` (private repo `andykarpov/karabas-go-notes`, `link.sh` there makes the links). Its `MEMORY.md` is split by repo; commit and push it after every memory change. This core: `oberon-core.md`.
