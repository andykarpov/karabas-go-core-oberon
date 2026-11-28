// The disk image on the kg_l2_img block port of a model (sdc_rd / sdc_wr / sdc_sector / sdc_busy /
// sdc_done / sdc_byte_*), as kg_l2_img does it: a request is taken with busy, a read streams 512 bytes
// (one a clock), a write reads them, done ends it. step() before each rising edge of the clock of the port.
// The write as kg_l2_img with OUT_LATENCY 2: its sdc_byte_addr is a register (here: the value set at
// step k is the one a register shows after edge k-1) and it takes sdc_byte_out_data in the clock that
// ends with edge c+2, c the edge that loaded the address: the byte of the address set at step k is read
// at step k+1.
#pragma once
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

struct SdHost {
	std::vector<unsigned char> disk;
	enum { IDLE, RD, WR, DONE } bs = IDLE;
	int bpos = 0, nrd = 0, nwr = 0;
	uint32_t bsec = 0;
	unsigned char wbuf[512];

	bool load(const std::string &fn) {
		FILE *f = fopen(fn.c_str(), "rb");
		if (!f) { perror(fn.c_str()); return false; }
		fseek(f, 0, SEEK_END); disk.resize(ftell(f)); fseek(f, 0, SEEK_SET);
		bool ok = fread(disk.data(), 1, disk.size(), f) == disk.size();
		fclose(f);
		return ok;
	}
	bool save(const std::string &fn) {
		FILE *f = fopen(fn.c_str(), "wb");
		if (!f) { perror(fn.c_str()); return false; }
		fwrite(disk.data(), 1, disk.size(), f); fclose(f);
		return true;
	}
	template <class T> void step(T *t) {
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
			if (bpos < 512) t->sdc_byte_addr = bpos;
			if (bpos >= 1) wbuf[bpos - 1] = t->sdc_byte_out_data;
			if (++bpos == 513) {
				size_t o = (size_t)bsec * 512;
				if (disk.size() < o + 512) disk.resize(o + 512, 0);
				memcpy(&disk[o], wbuf, 512);
				bs = DONE;
			}
			break;
		case DONE:
			t->sdc_done = 1; t->sdc_busy = 0; bs = IDLE;
			break;
		}
	}
};

// a 1024 x 768 frame as PGM: px(x, y) with y = 0 at the top
template <class F> static void write_pgm(const char *fn, F px) {
	FILE *f = fopen(fn, "wb");
	fprintf(f, "P5\n1024 768\n255\n");
	for (int y = 0; y < 768; y++)
		for (int x = 0; x < 1024; x++) fputc(px(x, y) ? 255 : 0, f);
	fclose(f);
}
