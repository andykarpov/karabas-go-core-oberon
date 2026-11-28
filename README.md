# Project Oberon core for Karabas Go / Mini / Mini G

[Русская версия](README.ru.md)

The Project Oberon workstation (Niklaus Wirth and Jürg Gutknecht, Revised Edition 2013: the RISC5 CPU with floating point, 1 MB of RAM, a 1024 × 768 monochrome display, keyboard, three-button mouse, the Oberon file system on an SD card) for the Karabas Go board family (Xilinx Spartan-6 XC6SLX25). The CPU and its devices are Wirth's Verilog; the 32-bit RAM of the original lives in the 16-bit SRAM of the boards. The system is the original one: its boot ROM and disk image run unchanged.

| Board | Video | Sound (line in only: Oberon has none) |
|---|---|---|
| Karabas Go | VGA 1024 × 768 | — |
| Karabas Mini | HDMI 1024 × 768 | HDMI, analog output |
| Karabas Mini G | HDMI 1024 × 768 | HDMI, I2S DAC |

The core file `oberon.kg` (in `src/`) is one file for all three boards.

Status: checked on Mini G (boot, typing, the mouse, running commands, copying a file, the file kept on the SD card over a cold reset). The Go and Mini builds have not been run on a board yet.

Speed: about half of the original 25 MHz board (each 32-bit word is two accesses to the 16-bit SRAM).

Contents: [Getting started](#getting-started) · [The disk](#the-disk) · [Keys and mouse](#keys-and-mouse) · [RS-232](#rs-232) · [What is not there](#what-is-not-there) · [How the core works](#how-the-core-works) · [Building](#building) · [Licence and sources](#licence-and-sources)

## Getting started

1. Copy `oberon.kg` to the root of the SD card.
2. Put the disk image at `/oberon/oberon.dsk`: `oberon-disk.zip` of the releases of this repository, unpacked (64 MB), or made from Wirth's image (see [The disk](#the-disk)).
3. Choose Project Oberon in the core menu: the Oberon desktop with `System.Log` and `System.Tool`.

The book "Project Oberon" (projectoberon.com) describes the system; the commands in `System.Tool` are executed with the middle mouse button.

## The disk

The disk of Oberon is an image file on the SD card, chosen in the OSD item **Disk** (`/oberon/*.dsk`, default `/oberon/oberon.dsk`). The file holds the Oberon file system from its first block (as the disk images of the oberon-risc-emu emulator); the core maps it where Oberon expects it on its SD card. The firmware does not make a file larger, and Oberon may use any sector of its 64 MB file system: the image must be 64 MB.

`src/tools/mkimg.py in out` makes such an image from `RISC.img` of `RISCimg.zip` (projectoberon.com: a raw card image) or from a compact image of oberon-risc-emu (`DiskImage/*.dsk`): `python3 src/tools/mkimg.py RISC.img oberon.dsk`.

Choosing another image in the OSD starts Oberon again from that disk.

## Keys and mouse

The keyboard and the mouse of the board are those of Oberon. Without a middle button: hold the left Alt for it.

| Key | Action |
|---|---|
| F12 | Reset: the reset button of the original board (Oberon aborts the running command, the files stay) |
| Menu+F12 | Cold reset: Oberon is loaded again from the disk |

The OSD item **Display** inverts the screen (black on white).

## RS-232

The serial port of Oberon is the USB serial port of the board (on Linux the `-if02` port): `PCLink1.Run` in Oberon and a PCLink client on the PC should move files (not tried yet).

## What is not there

- The network (the nRF24 radio on the second SPI port), the GPIO port, the LEDs and switches of the original board.
- More RAM, colour, other resolutions, Extended Oberon: they need another build of the Oberon system (the backlog, `docs/BACKLOG.md`).

## How the core works

- `src/rtl/oberon/`: Wirth's Verilog (RISC5 with a clock enable on its registers, marked `karabas:`).
- `src/rtl/karabas/obe_soc.v`: the machine of `RISC5Top.v` (PROM, the I/O registers, the millisecond timer); `obe_sram.v`: the 1 MB in the SRAM (two halfwords a word) and the clock of the CPU; `obe_video.v`: 1024 × 768 at 60 Hz from the frame at 0E7F00H; `obe_sd.v`: the SD card at the level of the SPI register, on the file mounter of the firmware; `obe_input.v`: the keyboard and the mouse of the firmware.
- `docs/PLAN.md` (Russian): the phases, the measurements, the decisions.

## Building

Needed: Xilinx ISE 14.7, Python 3; for the simulation Verilator 5.

```
cd src
make go mini minig        # the bitstreams and oberon.kg
python3 tools/mktops.py   # after a change of rtl/karabas_minig_top.v: the Go / Mini tops and ucf
sim/run_checks.sh         # fast checks (the SD card, the video, the resets)
sim/run_desktop.sh        # the desktop: typing and running a command that writes a file (~2 min)
```

## Licence and sources

- Our code: ISC (`LICENSE`).
- Project Oberon (the Verilog in `src/rtl/oberon/`, the Oberon sources in `upstream/`, the boot ROM `prom.mem`, the disk image): Revised Edition 2013, © Niklaus Wirth, Jürg Gutknecht, Paul Reed, ISC-style licence (`LICENSE.ProjectOberon`). Sources: www.inf.ethz.ch/personal/wirth/ProjectOberon, projectoberon.com (`upstream/SOURCE.txt`).
- The disk image format of the oberon-risc-emu emulator (Peter De Wachter, ISC).
- The modules of the boards: karabas-go-modules.
