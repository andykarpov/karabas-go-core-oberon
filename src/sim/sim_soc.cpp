// Ф1 host of tb_soc: clk 75 MHz, clk_pix 65 MHz, the disk image (sdhost.h), LEDs / RS-232 log, frames of
// the RAM (frame_<ms>.pgm) and of the video output (video_<ms>.pgm, the first whole frame after <ms>).
//   obj_soc/Vtb_soc --img disk.dsk [--ms N] [--frame-ms a,b,..] [--video-ms a,b,..] [--out dir] [--wr]
//                   [--pattern]
// --pattern: the frame memory filled with a pseudo-random pattern at the start (BootLoad does not touch
// it): the video test (sim/run_checks.sh) compares video_<ms>.pgm with frame_<ms>.pgm.
// clk_pix runs only from 20 ms before the first --video-ms (the video slows the model down).
#include "Vtb_soc.h"
#include "Vtb_soc___024root.h"
#include "Vtb_soc_tb_soc.h"
#include "verilated.h"
#include "sdhost.h"
#include <cstdlib>
#include <vector>

static const double SYS_PS = 1e12 / 75e6, PIX_PS = 1e12 / 65e6;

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
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		if (a == "--img" && i + 1 < argc) img = argv[++i];
		else if (a == "--ms" && i + 1 < argc) ms_end = atof(argv[++i]);
		else if (a == "--out" && i + 1 < argc) out = argv[++i];
		else if (a == "--wr") wback = true;
		else if (a == "--pattern") pattern = true;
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
	int vx = 0, vy = -1, prev_vs = 1, prev_de = 0;
	bool vcap = false;
	double end_ps = ms_end * 1e9;
	while (tps < end_ps) {
		if (next_sys < pix_from) next_pix = next_sys + 1;   // clk_pix stopped until pix_from
		if (next_sys <= next_pix) {
			tps = next_sys; next_sys += SYS_PS / 2;
			if (!t->clk) {   // rising edge of clk
				if (cyc == 100) t->reset = 0;
				sd.step(t);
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
				if (prev_vs && !t->vs) {   // frame start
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
