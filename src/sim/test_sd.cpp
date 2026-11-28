// Directed test of obe_sd (seconds): the SD commands of BootLoad / Kernel through the SPI register,
// reads and writes on a synthetic image (sdhost.h). Exit code 0 = PASS. Built by sim/run_checks.sh.
#include "Vobe_sd.h"
#include "verilated.h"
#include "sdhost.h"
#include <cstdlib>

static Vobe_sd *t;
static SdHost sd;
static int fails = 0;
static const uint32_t OFS = 0x80002;

static void tick() { sd.step(t); t->clk = 1; t->eval(); t->clk = 0; t->eval(); }
static uint32_t xfer(uint32_t v, bool fast) {
	t->tx = v; t->fast = fast; t->start = 1; tick(); t->start = 0;
	for (int i = 0; !t->rdy; i++) { tick(); if (i > 100) { printf("FAIL: no rdy\n"); exit(1); } }
	tick();   // the CPU reads a clock later at least
	return t->rx;
}
static int spi(int b) { return xfer(b & 0xff, false) & 0xff; }
static void check(bool c, const char *what) { printf("%s %s\n", c ? "ok  " : "FAIL", what); if (!c) fails++; }
static int cmd(int n, uint32_t arg) {
	t->sel = 1;
	spi(0x40 | n); for (int i = 24; i >= 0; i -= 8) spi(arg >> i); spi(n == 0 ? 0x95 : n == 8 ? 0x87 : 0xff);
	int r = 0xff;
	for (int i = 0; i < 32 && (r = spi(0xff)) >= 0x80; i++) ;
	return r;
}
static void wait_ms(int n) { for (int i = 0; i < n; i++) tick(); }
static bool read_block(uint32_t lba, unsigned char *buf) {
	if (cmd(17, lba) != 0) return false;
	int d, i = 0;
	while ((d = spi(0xff)) != 0xfe) { if (++i > 100000) return false; wait_ms(1); }
	for (int w = 0; w < 128; w++) { uint32_t v = xfer(0xffffffff, true); memcpy(buf + 4 * w, &v, 4); }
	spi(0xff); spi(0xff); t->sel = 0; spi(0xff);
	return true;
}
static int write_block(uint32_t lba, const unsigned char *buf) {
	if (cmd(24, lba) != 0) return -1;
	spi(0xfe);
	for (int w = 0; w < 128; w++) { uint32_t v; memcpy(&v, buf + 4 * w, 4); xfer(v, true); }
	spi(0xff); spi(0xff);
	int d = 0xff, i = 0;
	while (((d = spi(0xff)) & 0x1f) != 5) if (++i > 10) return -2;
	i = 0;
	while (spi(0xff) != 0xff) { if (++i > 100000) return -3; wait_ms(1); }   // busy (00) until done
	t->sel = 0; spi(0xff);
	return i;
}

int main(int argc, char **argv) {
	Verilated::commandArgs(argc, argv);
	t = new Vobe_sd;
	sd.disk.resize(64 * 512);
	uint32_t x = 1;
	for (auto &b : sd.disk) { x = x * 1103515245 + 12345; b = x >> 24; }
	std::vector<unsigned char> orig = sd.disk;
	t->mounted = 1; t->reset = 1; tick(); tick(); t->reset = 0; tick();

	t->sel = 0;
	check(spi(0xff) == 0xff, "not selected: FF");
	check(cmd(0, 0) == 0x01, "CMD0 -> 01");
	int r = cmd(8, 0x1aa); int b1 = spi(0xff), b2 = spi(0xff), b3 = spi(0xff), b4 = spi(0xff);
	check(r == 0x01 && b1 == 0 && b2 == 0 && b3 == 1 && b4 == 0xaa, "CMD8 -> 01 000001AA");
	int a41 = 0xff;
	for (int i = 0; i < 3 && a41 != 0; i++) { cmd(55, 0); a41 = cmd(41, 1u << 30); }
	check(a41 == 0, "ACMD41 -> 00");
	check(cmd(16, 512) == 0, "CMD16 -> 00");
	r = cmd(58, 0); int ocr = spi(0xff);
	check(r == 0 && (ocr & 0x40), "CMD58 -> 00, CCS");
	spi(0xff); spi(0xff); spi(0xff); t->sel = 0; spi(0xff);

	unsigned char buf[512], pat[512];
	check(read_block(OFS + 5, buf) && !memcmp(buf, &orig[5 * 512], 512), "CMD17 block OFS+5 = file block 5");
	check(read_block(OFS - 1, buf) && buf[0] == 0 && !memcmp(buf, buf + 1, 511), "CMD17 below OFS = zeros");
	for (int i = 0; i < 512; i++) pat[i] = i * 7 + 3;
	int busy = write_block(OFS + 10, pat);
	check(busy >= 0, "CMD24 block OFS+10: 05, busy, ready");
	printf("     busy bytes %d, blocks written %d\n", busy, sd.nwr);
	check(!memcmp(&sd.disk[10 * 512], pat, 512), "file block 10 = the written data");
	check(!memcmp(&sd.disk[0], &orig[0], 10 * 512) && !memcmp(&sd.disk[11 * 512], &orig[11 * 512], 53 * 512), "other blocks unchanged");
	int nwr = sd.nwr;
	check(write_block(OFS - 2, pat) >= 0 && sd.nwr == nwr, "CMD24 below OFS: accepted, dropped");
	check(read_block(OFS + 10, buf) && !memcmp(buf, pat, 512), "CMD17 reads the written block back");
	check(write_block(OFS + 70, pat) >= 0 && sd.disk.size() == 71 * 512, "CMD24 past the end of the file grows it (host)");
	printf("%s\n", fails ? "FAIL" : "PASS");
	delete t;
	return fails ? 1 : 0;
}
