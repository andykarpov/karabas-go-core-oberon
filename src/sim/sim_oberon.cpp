// Ф0 host of tb_oberon: clock, reset, the disk image on the kg_l2_img block port, LEDs / RS-232 log,
// frames of the display memory (1024 x 768 x 1 at 0E7F00H) as PGM.
//   obj/Vtb_oberon --img disk.dsk [--ms N] [--frame-ms a,b,..] [--out dir] [--wr] [--reset ms[:cold],..]
// --reset: a reset of 0.1 ms at <ms> (warm: LNK kept, BootLoad does not load the disk; cold: LNK = 0)
// --wr: write the image back (default: writes stay in memory, the file is not changed).
#include "Vtb_oberon.h"
#include "Vtb_oberon___024root.h"
#include "Vtb_oberon_tb_oberon.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <map>

#ifndef CLK_KHZ
#define CLK_KHZ 50000
#endif
static const double CLK_HZ = CLK_KHZ * 1e3;

int main(int argc, char **argv) {
	std::string img, out = ".";
	double ms_end = 3000;
	std::vector<double> frames;
	bool wback = false;
	std::vector<std::pair<double, bool>> resets;
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		if (a == "--img" && i + 1 < argc) img = argv[++i];
		else if (a == "--ms" && i + 1 < argc) ms_end = atof(argv[++i]);
		else if (a == "--out" && i + 1 < argc) out = argv[++i];
		else if (a == "--wr") wback = true;
		else if (a == "--reset" && i + 1 < argc) {
			char *s = argv[++i];
			for (char *t = strtok(s, ","); t; t = strtok(nullptr, ","))
				resets.push_back({atof(t), strstr(t, ":cold") != nullptr});
		}
		else if (a == "--frame-ms" && i + 1 < argc) {
			char *s = argv[++i];
			for (char *t = strtok(s, ","); t; t = strtok(nullptr, ",")) frames.push_back(atof(t));
		} else { fprintf(stderr, "unknown option %s\n", a.c_str()); return 2; }
	}
	if (frames.empty()) frames.push_back(ms_end);
	std::vector<unsigned char> disk;
	if (!img.empty()) {
		FILE *f = fopen(img.c_str(), "rb");
		if (!f) { perror(img.c_str()); return 1; }
		fseek(f, 0, SEEK_END); disk.resize(ftell(f)); fseek(f, 0, SEEK_SET);
		if (fread(disk.data(), 1, disk.size(), f) != disk.size()) { perror("read"); return 1; }
		fclose(f);
	}
	Verilated::commandArgs(argc, argv);
	Vtb_oberon *t = new Vtb_oberon;
	t->sd_mounted = !disk.empty();
	t->reset = 1; t->clk = 0; t->eval();

	// block port state
	enum { IDLE, RD, WR, DONE } bs = IDLE;
	int bpos = 0; uint32_t bsec = 0; int nrd = 0, nwr = 0;
	std::vector<unsigned char> wbuf(512);
	int leds = -1;
	uint64_t cyc = 0, need = 0, ces = 0;
	size_t fi = 0;
	uint64_t end = (uint64_t)(ms_end * 1e-3 * CLK_HZ);
	std::string line;
	while (cyc < end) {
		if (cyc == 100) t->reset = 0;
		for (auto &r : resets) {
			uint64_t c0 = (uint64_t)(r.first * 1e-3 * CLK_HZ);
			if (cyc == c0) { t->reset = 1; t->cold = r.second; printf("[%8.2f ms] %s reset\n", cyc / CLK_HZ * 1e3, r.second ? "cold" : "warm"); }
			if (cyc == c0 + (uint64_t)(1e-4 * CLK_HZ)) { t->reset = 0; t->cold = 0; }
		}
		// inputs before the rising edge
		t->sdc_byte_in_strobe = 0; t->sdc_done = 0;
		switch (bs) {
		case IDLE:
			if (t->sdc_rd) { bs = RD; bsec = t->sdc_sector; bpos = -4; t->sdc_busy = 1; nrd++; }
			else if (t->sdc_wr) { bs = WR; bsec = t->sdc_sector; bpos = 0; t->sdc_busy = 1; nwr++; }
			break;
		case RD:
			if (bpos >= 0 && bpos < 512) {
				size_t o = (size_t)bsec * 512 + bpos;
				t->sdc_byte_in_strobe = 1; t->sdc_byte_addr = bpos;
				t->sdc_byte_in_data = o < disk.size() ? disk[o] : 0;
			}
			if (++bpos == 512) bs = DONE;
			break;
		case WR:
			// address bpos now, its byte two clocks later
			if (bpos < 512) t->sdc_byte_addr = bpos;
			if (bpos >= 2) wbuf[bpos - 2] = t->sdc_byte_out_data;
			if (++bpos == 514) {
				size_t o = (size_t)bsec * 512;
				if (disk.size() < o + 512) disk.resize(o + 512, 0);
				memcpy(&disk[o], wbuf.data(), 512);
				bs = DONE;
			}
			break;
		case DONE:
			t->sdc_done = 1; t->sdc_busy = 0; bs = IDLE;
			break;
		}
		t->clk = 1; t->eval();
		if (t->ce_o) { ces++; if (t->mem_need_o) need++; }
		t->clk = 0; t->eval();
		cyc++;
		if (t->leds != leds) {
			leds = t->leds;
			printf("[%8.2f ms] LEDs %02X\n", cyc / CLK_HZ * 1e3, leds);
		}
		if (t->uart_tx_wr) printf("[%8.2f ms] RS-232 %02X\n", cyc / CLK_HZ * 1e3, t->uart_tx_data);  // includes ce: one clock
		if (fi < frames.size() && cyc >= (uint64_t)(frames[fi] * 1e-3 * CLK_HZ)) {
			char fn[512];
			snprintf(fn, sizeof fn, "%s/frame_%05.0f.pgm", out.c_str(), frames[fi]);
			FILE *f = fopen(fn, "wb");
			fprintf(f, "P5\n1024 768\n255\n");
			auto &ram = t->rootp->tb_oberon->ram;
			for (int row = 0; row < 768; row++) {
				int y = 767 - row;
				for (int x = 0; x < 1024; x++) {
					uint32_t w = ram[(0xE7F00 + y * 128 + (x / 32) * 4) / 4];
					fputc((w >> (x % 32)) & 1 ? 255 : 0, f);
				}
			}
			fclose(f);
			printf("[%8.2f ms] frame %s\n", cyc / CLK_HZ * 1e3, fn);
			fi++;
		}
	}
	printf("end %.1f ms: CPU cycles %llu, of them with RAM %llu (%.1f %%), blocks read %d written %d\n",
		cyc / CLK_HZ * 1e3, (unsigned long long)ces, (unsigned long long)need, 100.0 * need / ces, nrd, nwr);
	if (wback && !img.empty()) {
		FILE *f = fopen(img.c_str(), "wb"); fwrite(disk.data(), 1, disk.size(), f); fclose(f);
	}
	delete t;
	return 0;
}
