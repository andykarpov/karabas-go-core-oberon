// Ф1 host of tb_soc: clk 75 MHz, clk_pix 65 MHz, the disk image (sdhost.h), LEDs / RS-232 log, frames of
// the RAM (frame_<ms>.pgm) and of the video output (video_<ms>.pgm, the first whole frame after <ms>).
//   obj_soc/Vtb_soc --img disk.dsk [--ms N] [--frame-ms a,b,..] [--video-ms a,b,..] [--out dir] [--wr]
//                   [--pattern] [--save file@ms] [--restore file] [--script file]
// --save: the model state at <ms> into <file> (Verilator --savable) and stop; --restore: go on from it
// (the image is loaded again: the boot does not write it; --ms counts from the start of the boot).
// --script: events, one a line: <ms> type <text> | <ms> key <name> (enter, esc, f12, lalt-down, lalt-up)
//   | <ms> move <x> <y> (absolute, y 0 = bottom, as Oberon) | <ms> btn <l|m|r> <down|up>
//   | <ms> frame <name> (the RAM frame as <out>/<name>.pgm). PS/2 bytes go to the model --kbd-gap ms
//   apart (default 1: a fast typist is ~0.1 ms / byte slower than that; 0.2 overflows the 16-byte FIFO
//   while Oberon draws the text), mouse reports 0.5 ms apart.
// --pattern: the frame memory filled with a pseudo-random pattern at the start (BootLoad does not touch
// it): the video test (sim/run_checks.sh) compares video_<ms>.pgm with frame_<ms>.pgm.
// clk_pix runs only from 20 ms before the first --video-ms (the video slows the model down).
#include "Vtb_soc.h"
#include "Vtb_soc___024root.h"
#include "Vtb_soc_tb_soc.h"
#include "verilated.h"
#include "verilated_save.h"
#include <deque>
#include <map>
#include "sdhost.h"
#include <cstdlib>
#include <array>
#include <algorithm>
#include <vector>

static const double SYS_PS = 1e12 / 75e6, PIX_PS = 1e12 / 65e6;

// set 2 make codes of the characters Oberon needs (US layout); shift flag in bit 8
static int ps2_of(char c) {
	static std::map<char, int> m;
	if (m.empty()) {
		const char *l = "abcdefghijklmnopqrstuvwxyz";
		const int lc[] = {0x1C,0x32,0x21,0x23,0x24,0x2B,0x34,0x33,0x43,0x3B,0x42,0x4B,0x3A,0x31,0x44,0x4D,0x15,0x2D,0x1B,0x2C,0x3C,0x2A,0x1D,0x22,0x35,0x1A};
		for (int i = 0; i < 26; i++) { m[l[i]] = lc[i]; m[l[i] - 32] = lc[i] | 0x100; }
		const int dc[] = {0x45,0x16,0x1E,0x26,0x25,0x2E,0x36,0x3D,0x3E,0x46};
		for (int i = 0; i < 10; i++) m['0' + i] = dc[i];
		m[' '] = 0x29; m['.'] = 0x49; m[','] = 0x41; m['='] = 0x55; m['-'] = 0x4E; m['/'] = 0x4A;
		m['>'] = 0x49 | 0x100; m['<'] = 0x41 | 0x100; m['~'] = 0x0E | 0x100; m['*'] = 0x3E | 0x100;
		m['@'] = 0x1E | 0x100; m['^'] = 0x36 | 0x100; m['\n'] = 0x5A;
	}
	auto i = m.find(c);
	return i == m.end() ? -1 : i->second;
}

struct Ev { double ms; std::string cmd, a, b; };

static std::vector<double> list(char *s) {
	std::vector<double> v;
	for (char *t = strtok(s, ","); t; t = strtok(nullptr, ",")) v.push_back(atof(t));
	return v;
}

int main(int argc, char **argv) {
	std::string img, out = ".";
	double ms_end = 1000;
	std::vector<double> frames, vframes;
	bool wback = false, pattern = false;
	std::string save_fn, restore_fn, script_fn;
	double save_ms = -1, kbd_gap = 1.0;
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		if (a == "--img" && i + 1 < argc) img = argv[++i];
		else if (a == "--ms" && i + 1 < argc) ms_end = atof(argv[++i]);
		else if (a == "--out" && i + 1 < argc) out = argv[++i];
		else if (a == "--wr") wback = true;
		else if (a == "--pattern") pattern = true;
		else if (a == "--save" && i + 1 < argc) {
			std::string v = argv[++i]; size_t at = v.rfind('@');
			if (at == std::string::npos) { fprintf(stderr, "--save file@ms\n"); return 2; }
			save_fn = v.substr(0, at); save_ms = atof(v.c_str() + at + 1);
		}
		else if (a == "--restore" && i + 1 < argc) restore_fn = argv[++i];
		else if (a == "--script" && i + 1 < argc) script_fn = argv[++i];
		else if (a == "--kbd-gap" && i + 1 < argc) kbd_gap = atof(argv[++i]);
		else if (a == "--frame-ms" && i + 1 < argc) frames = list(argv[++i]);
		else if (a == "--video-ms" && i + 1 < argc) vframes = list(argv[++i]);
		else { fprintf(stderr, "unknown option %s\n", a.c_str()); return 2; }
	}
	SdHost sd;
	if (!img.empty() && !sd.load(img)) return 1;
	Verilated::commandArgs(argc, argv);
	Vtb_soc *t = new Vtb_soc;
	t->sd_mounted = !sd.disk.empty();
	t->reset = 1; t->clk = 0; t->clk_pix = 0; t->eval();
	auto &sram = t->rootp->tb_soc->sram;
	// events
	std::vector<Ev> evs;
	if (!script_fn.empty()) {
		FILE *f = fopen(script_fn.c_str(), "r");
		if (!f) { perror(script_fn.c_str()); return 1; }
		char line[1024];
		while (fgets(line, sizeof line, f)) {
			if (line[0] == '#' || line[0] == '\n') continue;
			Ev e; char c[64]; int n = 0;
			if (sscanf(line, "%lf %63s %n", &e.ms, c, &n) < 2) continue;
			e.cmd = c;
			std::string rest = line + n;
			while (!rest.empty() && (rest.back() == '\n' || rest.back() == '\r')) rest.pop_back();
			size_t sp = rest.find(' ');
			if (e.cmd == "type") e.a = rest;
			else { e.a = rest.substr(0, sp); e.b = sp == std::string::npos ? "" : rest.substr(sp + 1); }
			evs.push_back(e);
		}
		fclose(f);
	}
	size_t ei = 0;
	std::deque<int> bytes;          // PS/2 bytes to send, -1 = a pause
	std::deque<std::array<int, 3>> mreps;   // mouse reports {dx, dy (down +), buttons}
	int mx = 512, my = 384, mb = 0; // our idea of the position (as obe_input), y 0 = bottom
	double next_kbd = 0, next_ms = 0;
	if (pattern) {
		uint32_t x = 12345;
		for (uint32_t a = 0xE7F00 / 2; a < 0x100000 / 2; a++) { x = x * 1103515245 + 12345; sram[a] = x >> 16; }
	}

	double tps = 0, next_sys = SYS_PS / 2, next_pix = PIX_PS / 2;
	double pix_from = vframes.empty() ? 1e30 : (vframes[0] - 20) * 1e9;
	uint64_t cyc = 0, ces = 0, need = 0;
	int leds = -1;
	size_t fi = 0, vi = 0;
	// video capture
	std::vector<unsigned char> vbuf(1024 * 768);
	int vx = 0, vy = -1, prev_vs = 0, prev_de = 0;
	bool vcap = false;
	double end_ps = ms_end * 1e9;
	if (!restore_fn.empty()) {
		VerilatedRestore is; is.open(restore_fn.c_str());
		is >> *t;
		is.read(&tps, sizeof tps); is.read(&next_sys, sizeof next_sys); is.read(&next_pix, sizeof next_pix);
		is.read(&cyc, sizeof cyc); is.read(&ces, sizeof ces); is.read(&need, sizeof need);
		is.close();
		leds = t->leds;
		printf("[%8.2f ms] restored %s\n", tps * 1e-9, restore_fn.c_str());
		pix_from = vframes.empty() ? 1e30 : (vframes[0] - 20) * 1e9;
		while (fi < frames.size() && frames[fi] * 1e9 < tps) fi++;
	}
	auto key = [&](int code, bool up) {
		if (code & 0x200) bytes.push_back(0xE0);
		if (up) bytes.push_back(0xF0);
		bytes.push_back(code & 0xff);
	};
	while (tps < end_ps) {
		if (save_ms >= 0 && tps >= save_ms * 1e9 && t->clk == 0 && sd.bs == SdHost::IDLE) {
			VerilatedSave os; os.open(save_fn.c_str());
			os << *t;
			os.write(&tps, sizeof tps); os.write(&next_sys, sizeof next_sys); os.write(&next_pix, sizeof next_pix);
			os.write(&cyc, sizeof cyc); os.write(&ces, sizeof ces); os.write(&need, sizeof need);
			os.close();
			printf("[%8.2f ms] saved %s\n", tps * 1e-9, save_fn.c_str());
			break;
		}
		// script events
		while (ei < evs.size() && tps >= evs[ei].ms * 1e9) {
			Ev &e = evs[ei++];
			printf("[%8.2f ms] %s %s %s\n", tps * 1e-9, e.cmd.c_str(), e.a.c_str(), e.b.c_str());
			if (e.cmd == "type") {
				for (char c : e.a) {
					int k = ps2_of(c);
					if (k < 0) { fprintf(stderr, "no key for '%c'\n", c); continue; }
					if (k & 0x100) key(0x12, false);
					key(k & 0xff, false); key(k & 0xff, true);
					if (k & 0x100) key(0x12, true);
				}
			} else if (e.cmd == "key") {
				if (e.a == "enter") { key(0x5A, false); key(0x5A, true); }
				else if (e.a == "esc") { key(0x76, false); key(0x76, true); }
				else if (e.a == "f12") { key(0x07, false); key(0x07, true); }
				else if (e.a == "lalt-down") key(0x11, false);
				else if (e.a == "lalt-up") key(0x11, true);
				else fprintf(stderr, "unknown key %s\n", e.a.c_str());
			} else if (e.cmd == "move") {
				int tx = atoi(e.a.c_str()), ty = atoi(e.b.c_str());
				while (mx != tx || my != ty) {
					int dx = std::max(-100, std::min(100, tx - mx)), dy = std::max(-100, std::min(100, ty - my));
					mreps.push_back({dx, -dy, mb}); mx += dx; my += dy;
				}
			} else if (e.cmd == "btn") {
				int bit = e.a == "l" ? 1 : e.a == "r" ? 2 : 4;
				mb = e.b == "down" ? mb | bit : mb & ~bit;
				mreps.push_back({0, 0, mb});
			} else if (e.cmd == "frame") {
				char fn[512];
				snprintf(fn, sizeof fn, "%s/%s.pgm", out.c_str(), e.a.c_str());
				write_pgm(fn, [&](int x, int y) {
					uint32_t a = 0xE7F00 + (767 - y) * 128 + (x / 32) * 4;
					uint32_t w = sram[a / 2] | (uint32_t)sram[a / 2 + 1] << 16;
					return (w >> (x % 32)) & 1;
				});
				printf("[%8.2f ms] frame %s\n", tps * 1e-9, fn);
			}
		}
		if (next_sys < pix_from) next_pix = next_sys + 1;   // clk_pix stopped until pix_from
		if (next_sys <= next_pix) {
			tps = next_sys; next_sys += SYS_PS / 2;
			if (!t->clk) {   // rising edge of clk
				if (cyc == 100) t->reset = 0;
				sd.step(t);
				t->ps2_wr = 0; t->ms_wr = 0;
				if (tps >= next_kbd && !bytes.empty()) {
					t->ps2_code = bytes.front(); t->ps2_wr = 1; bytes.pop_front();
					next_kbd = tps + kbd_gap * 1e9;
				}
				if (tps >= next_ms && !mreps.empty()) {
					auto m = mreps.front(); mreps.pop_front();
					t->ms_dx = m[0] & 0xff; t->ms_dy = m[1] & 0xff; t->ms_b = m[2]; t->ms_wr = 1;
					next_ms = tps + 0.5e9;
				}
				if (getenv("DBG") && cyc >= 95 && cyc < 300) printf("clk %llu ce %d adr %06X need %d q %08X\n", (unsigned long long)cyc, t->ce_o, t->adr_o, t->mem_need_o, t->ram_q_o);
				t->clk = 1; t->eval();
				if (t->ce_o) { ces++; if (t->mem_need_o) need++; }
				cyc++;
				if (t->leds != leds) { leds = t->leds; printf("[%8.2f ms] LEDs %02X\n", tps * 1e-9, leds); }
				if (t->uart_tx_wr) printf("[%8.2f ms] RS-232 %02X\n", tps * 1e-9, t->uart_tx_data);
				if (fi < frames.size() && tps >= frames[fi] * 1e9) {
					char fn[512];
					snprintf(fn, sizeof fn, "%s/frame_%05.0f.pgm", out.c_str(), frames[fi]);
					write_pgm(fn, [&](int x, int y) {
						uint32_t a = 0xE7F00 + (767 - y) * 128 + (x / 32) * 4;   // byte address of the word
						uint32_t w = sram[a / 2] | (uint32_t)sram[a / 2 + 1] << 16;
						return (w >> (x % 32)) & 1;
					});
					printf("[%8.2f ms] frame %s\n", tps * 1e-9, fn);
					fi++;
				}
			} else { t->clk = 0; t->eval(); }
		} else {
			tps = next_pix; next_pix += PIX_PS / 2;
			t->clk_pix = !t->clk_pix; t->eval();
			if (t->clk_pix) {
				if (!prev_vs && t->vs) {   // frame start (vs high active)
					if (vcap) {
						char fn[512];
						snprintf(fn, sizeof fn, "%s/video_%05.0f.pgm", out.c_str(), vframes[vi]);
						write_pgm(fn, [&](int x, int y) { return vbuf[y * 1024 + x]; });
						printf("[%8.2f ms] video frame %s\n", tps * 1e-9, fn);
						vcap = false; vi++;
					}
					if (vi < vframes.size() && tps >= vframes[vi] * 1e9) vcap = true;
					vy = -1;
				}
				if (t->de && !prev_de) { vy++; vx = 0; }
				if (t->de && vcap && vy >= 0 && vy < 768 && vx < 1024) vbuf[vy * 1024 + vx] = t->pix;
				if (t->de) vx++;
				prev_vs = t->vs; prev_de = t->de;
			}
		}
	}
	printf("end %.1f ms: CPU clocks %llu, with RAM %llu (%.1f %%), %.2f clk per CPU clock, blocks read %d written %d\n",
		tps * 1e-9, (unsigned long long)ces, (unsigned long long)need, 100.0 * need / ces, (double)cyc / ces, sd.nrd, sd.nwr);
	if (wback && !img.empty()) sd.save(img);
	delete t;
	return 0;
}
