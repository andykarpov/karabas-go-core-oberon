`timescale 1ns / 1ps
`default_nettype wire

/*
 Project Oberon core for Karabas Mini before rev.G (HDMI, sigma-delta audio, PCM1808). Made by
 tools/mktops.py from karabas_minig_top.v (do not edit: change that one and run it): the same except
 the pins, the MCU link (MCU_SCK not on a clock pin), the audio (AUDIO_L / AUDIO_R) and MIDI_CLK.
 The RISC5 machine of obe_soc
 (docs/PLAN.md) on the board SRAM, with the board glue of karabas-go-modules. After the top of core-maximite.

 Clocks: one PLL, VCO 650 MHz (50 * 13): clk_65 65 MHz (1024 x 768 at 60 Hz, the OSD, HDMI), clk_ser /
 clk_ser_n 325 MHz (the serialiser), clk_mem 92.86 MHz (the CPU with ce, obe_sram, the I/O, the MCU link),
 clk_25 25 MHz (the ADC = 256 fs, the DAC), clk_8 8.125 MHz (FT_CLK_OUT).

 Memory: the 1 MB of Oberon in the SRAM (obe_sram: 16-bit halfwords, the clock enable of the CPU).
 Video: obe_video (the frame at 0E7F00H, white on black or inverted), the OSD of link v2 over it, HDMI.
 Disk: obe_sd (an SD card at the SPI register level) on slot 0 of the file mounter: a .dsk file of /oberon (the
 file system from block 0, as the images of oberon-risc-emu). The CPU waits in a cold reset until the
 firmware mounts it; every mount is a cold start.
 Keyboard / mouse: the PS/2 set 2 bytes (PS2_KIND 0) and the mouse reports of kg_mcu2 (obe_input).
 RS-232 of Oberon (PCLink): port 0 of kg_mcu2 (the USB serial).
 The base set of the board: the ADC (PCM1808: the line in and the SAM2695) -> PCM5102 and HDMI (48 kHz),
 the peaks of the mix to the mcu (AUX), MIDI_TX idle (1: no MIDI), FT_CLK_OUT 8.125 MHz, no tape (TAPE_OUT 0,
 no monitor). Mini G2: FLASH_CS_N (T3) = the SDRAM /CS, driven 0 (the SDRAM is unused: NOP commands).

 Soft switches (core.json "index"): 0 Reset (F12: the warm start, as the button of the original board),
 1 Cold reset (Menu+F12: LNK = 0, BootLoad loads the disk again), 2 Display (0 normal, 1 inverse).
*/

module karabas_mini_top (
	input wire CLK_50MHZ,

	inout wire UART_RX,
	inout wire UART_TX,
	inout wire UART_CTS,
	inout wire ESP_RESET_N,
	inout wire ESP_BOOT_N,

	output wire [20:0] MA,
	inout wire [15:0] MD,
	output wire [1:0] MWR_N,
	output wire [1:0] MRD_N,

	output wire [1:0] SDR_BA,
	output wire [12:0] SDR_A,
	output wire SDR_CLK,
	output wire [1:0] SDR_DQM,
	output wire SDR_WE_N,
	output wire SDR_CAS_N,
	output wire SDR_RAS_N,
	inout wire [15:0] SDR_DQ,

	output wire SD_CS_N,
	output wire SD_CLK,
	output wire SD_DI,
	input wire SD_DO,
	input wire SD_DET_N,

	input wire [7:0] VGA_R,
	input wire [7:0] VGA_G,
	input wire [7:0] VGA_B,
	input wire VGA_HS,
	input wire VGA_VS,

	output wire [3:0] TMDS_P,
	output wire [3:0] TMDS_N,

	output wire FT_SPI_CS_N,
	output wire FT_SPI_SCK,
	input wire FT_SPI_MISO,
	output wire FT_SPI_MOSI,
	input wire FT_INT_N,
	input wire FT_CLK,
	input wire FT_DE,
	input wire FT_AUDIO,
	input wire FT_DISP,
	output wire FT_RESET,
	output wire FT_CLK_OUT,

	output wire [2:0] WA,
	output wire [1:0] WCS_N,
	output wire WRD_N,
	output wire WWR_N,
	output wire WRESET_N,
	inout wire [15:0] WD,

	output wire TAPE_OUT,
	input wire TAPE_IN,

	output wire AUDIO_L,
	output wire AUDIO_R,

	output wire ADC_CLK,
	inout wire ADC_BCK,
	inout wire ADC_LRCK,
	input wire ADC_DOUT,

	input wire MCU_CS_N,
	input wire MCU_SCK,
	inout wire MCU_MOSI,
	output wire MCU_MISO,
	inout wire [3:0] MCU_IO, // [1] INT of link v2, [2] sd2 cs_n, [3] ft cs_n

	output wire MIDI_TX,

	output wire MIDI_CLK,
	output wire MIDI_RESET_N,

	output wire FLASH_CS_N,
	input wire FLASH_DO,
	output wire FLASH_DI,
	output wire FLASH_SCK,
	output wire FLASH_WP_N,
	output wire FLASH_HOLD_N
);

// ------------------------------------------------------------------ unused

assign WA = 3'b000;
assign WCS_N = 2'b11;
assign WRD_N = 1'b1;
assign WWR_N = 1'b1;
assign WRESET_N = 1'b1;
assign WD = 16'bz;

assign ESP_RESET_N = 1'bz;
assign ESP_BOOT_N = 1'bz;
assign UART_RX = 1'bz;
assign UART_TX = 1'bz;
assign UART_CTS = 1'bz;

assign TAPE_OUT = 1'b0;
assign FT_RESET = 1'b1;
assign MIDI_TX = 1'b1;

// the SDRAM is not used: NOP (RAS / CAS / WE high), the data bus released
assign SDR_BA = 2'b00;
assign SDR_A = 13'd0;
assign SDR_CLK = 1'b0;
assign SDR_DQM = 2'b11;
assign SDR_WE_N = 1'b1;
assign SDR_CAS_N = 1'b1;
assign SDR_RAS_N = 1'b1;
assign SDR_DQ = 16'bz;

// FLASH_CS_N (T3) is the SDRAM /CS of Mini G2 (rev G: tied low on the board): always selected
assign FLASH_CS_N = 1'b0;
assign FLASH_DI = 1'b1;
assign FLASH_SCK = 1'b0;
assign FLASH_WP_N = 1'b1;
assign FLASH_HOLD_N = 1'b1;

// ------------------------------------------------------------------ clocks

wire [5:0] pll_clk;
wire pll_locked;
kg_pll #(
	.CLKIN_PERIOD(20.0),
	.CLKFBOUT_MULT(13),      // VCO 650 MHz
	.CLKOUT0_DIVIDE(10),     // clk_65 65 MHz
	.CLKOUT1_DIVIDE(2),      // clk_ser 325 MHz
	.CLKOUT2_DIVIDE(2),      // clk_ser_n 325 MHz, 180 degrees
	.CLKOUT2_PHASE(180.0),
	.CLKOUT3_DIVIDE(7),      // clk_mem 92.86 MHz
	.CLKOUT4_DIVIDE(26),     // clk_25 25 MHz
	.CLKOUT5_DIVIDE(80)      // clk_8 8.125 MHz
) pll (
	.clk_in(CLK_50MHZ),
	.rst(1'b0),
	.clk_out(pll_clk),
	.locked(pll_locked)
);
wire clk_65 = pll_clk[0];
wire clk_ser = pll_clk[1];
wire clk_ser_n = pll_clk[2];
wire clk_mem = pll_clk[3];
wire clk_25 = pll_clk[4];
wire clk_8 = pll_clk[5];

(* KEEP = "TRUE" *) wire areset_async = ~pll_locked;
wire areset, areset_65, areset_25;
kg_sync #(.W(1), .STAGES(2), .INIT(1'b1)) sync_areset (.clk(clk_mem), .d(areset_async), .q(areset));
kg_sync #(.W(1), .STAGES(2), .INIT(1'b1)) sync_areset_65 (.clk(clk_65), .d(areset_async), .q(areset_65));
kg_sync #(.W(1), .STAGES(2), .INIT(1'b1)) sync_areset_25 (.clk(clk_25), .d(areset_async), .q(areset_25));

// the SAM2695 synth: out of reset, its clock 12 MHz (clk_25 * 12 / 25 by a DCM: the outputs of the
// PLL are taken)
wire clk_midi;
kg_dcm #(.CLKIN_PERIOD(40.0), .CLKFX_MULTIPLY(12), .CLKFX_DIVIDE(25)) dcm_midi (
	.clk_in(clk_25), .rst(areset_async), .clk_fx(clk_midi), .clk_fx180(), .clk_0(), .locked()
);
ODDR2 oddr_midi_clk (.Q(MIDI_CLK), .C0(clk_midi), .C1(~clk_midi), .CE(1'b1), .D0(1'b1), .D1(1'b0), .R(1'b0), .S(1'b0));
assign MIDI_RESET_N = 1'b1;

ODDR2 oddr_ft_clk (.Q(FT_CLK_OUT), .C0(clk_8), .C1(~clk_8), .CE(1'b1), .D0(1'b1), .D1(1'b0), .R(1'b0), .S(1'b0));

// ------------------------------------------------------------------ MCU

// MCU_SCK is not on a clock pin before rev.G (CLOCK_DEDICATED_ROUTE = FALSE in the ucf)
wire mcu_sck = MCU_SCK, mcu_sck_ibufg = MCU_SCK;

wire mcu_int;
assign MCU_IO[1] = mcu_int;
assign MCU_IO[0] = 1'bz;
assign MCU_IO[3:2] = 2'bzz;

wire [7:0] ps2_code;
wire ps2_kind, ps2_wr;
wire [7:0] ms_dx, ms_dy, ms_b;
wire ms_wr;
wire [8*3-1:0] sw;
wire dvi_only;
wire ft_cs_n, ft_mosi, ft_spi_on, sd2_cs_n, sd2_mosi;
wire [15:0] dbg_addr;
reg [15:0] dbg_data = 16'd0;
wire osd_wr, osd_en, osd_zoom;
wire [11:0] osd_waddr;
wire [7:0] osd_wdata;
wire [23:0] osd_fg, osd_bg;
wire [1:0] osd_alpha, osd_place;
wire [4:0] osd_px, osd_ph;
wire [3:0] osd_py;
wire [5:0] osd_pw;
wire [31:0] port_out_data;
wire [3:0] port_out_wr, port_in_full;
wire [23:0] matrix_cmd;
wire matrix_cmd_wr;
wire [7:0] sdc_img_mounted, sdc_rd8, sdc_wr8, sdc_byte_in_data, sdc_byte_out_data;
wire [63:0] sdc_img_size;
wire [31:0] sdc_sector;
wire [8:0] sdc_byte_addr;
wire sdc_busy, sdc_done, sdc_error, sdc_byte_in_strobe;
wire uart_rx_rdy, uart_tx_wr;
wire [7:0] uart_tx_data;

kg_mcu2 #(
	.SW_N(3),
	.CS_FILTER(3),
	.CAPS(16'h0000),
	.ENABLE_OSD(1),
	.ENABLE_IMG(1),      // slot 0: the disk image (obe_sd)
	.IMG_OUT_LATENCY(2), // the sector buffer of obe_sd
	.ENABLE_PORTS(4'b0001), // port 0: the USB serial = RS-232 of Oberon
	.ENABLE_AUX(1),      // MATRIX_CMD: the audio peaks; DEBUG_*: the state of the core
	.ENABLE_FT(1),
	.ENABLE_SD2(1)
) mcu (
	.CLK(clk_mem),
	.N_RESET(~areset),

	.MCU_SCK(mcu_sck),
	.MCU_MOSI(MCU_MOSI),
	.MCU_MISO(MCU_MISO),
	.MCU_SS(MCU_CS_N),
	.MCU_INT(mcu_int),
	.MCU_SPI_FT_SS(MCU_IO[3]),
	.MCU_SPI_SD2_SS(MCU_IO[2]),

	.SW(sw), .SW_WR(), .SW_INDEX(), .SW_VALUE(), .HW_ID(), .DVI_ONLY(dvi_only), .CORE_BUILD(), .FW_BUILD(),
	.BUSY(), .BTNS(), .RELOAD_REQ(1'b0), .RELOAD_CORE(8'd0),

	.KBD(), .KBD_WR(),
	.PS2_CODE(ps2_code), .PS2_KIND(ps2_kind), .PS2_WR(ps2_wr),
	.MS_X(ms_dx), .MS_Y(ms_dy), .MS_Z(), .MS_B(ms_b), .MS_WR(ms_wr),
	.JOY_L(), .JOY_R(), .JOY_WR(),
	.PS2_CMD(16'h0000), .PS2_CMD_WR(1'b0),

	.LD_KIND(), .LD_SLOT(), .LD_SIZE(), .LD_EXT(), .LD_START(), .LD_ACTIVE(), .LD_END(),
	.LD_ADDR(), .LD_DATA(), .LD_WR(), .LD_READY(1'b1),

	.OSD_WR(osd_wr), .OSD_WADDR(osd_waddr), .OSD_WDATA(osd_wdata), .OSD_EN(osd_en),
	.OSD_FG(osd_fg), .OSD_BG(osd_bg), .OSD_ALPHA(osd_alpha), .OSD_PX(osd_px), .OSD_PY(osd_py),
	.OSD_PW(osd_pw), .OSD_PH(osd_ph), .OSD_PLACE(osd_place), .OSD_ZOOM(osd_zoom),

	.SDC_IMG_MOUNTED(sdc_img_mounted), .SDC_IMG_SIZE(sdc_img_size), .SDC_RD(sdc_rd8), .SDC_WR(sdc_wr8),
	.SDC_SECTOR(sdc_sector), .SDC_BUSY(sdc_busy), .SDC_DONE(sdc_done), .SDC_ERROR(sdc_error), .SDC_SLOT(),
	.SDC_BYTE_IN_STROBE(sdc_byte_in_strobe), .SDC_BYTE_ADDR(sdc_byte_addr), .SDC_BYTE_IN_DATA(sdc_byte_in_data),
	.SDC_BYTE_OUT_DATA(sdc_byte_out_data), .IMG_WP(), .IMG_PHYS_WR(), .IMG_PHYS(), .IMG_FLUSH(),
	.FDD_CHNG_WR(), .FDD_CHNG(),
	.BK_MOUNT(1'b0), .BK_FLUSHED(1'b0), .BK_SLOT(3'd0), .BK_SIZE(32'd0), .BK_KIND(8'd0), .BK_RESULT(8'd0),
	.FDD_CHNG_REQ(1'b0), .FDD_CHNG_DS(2'd0), .IMG_ACTIVE(),
	.PORT_OUT_DATA(port_out_data), .PORT_OUT_WR(port_out_wr), .PORT_OUT_READY({ 3'b111, ~uart_rx_rdy }),
	.PORT_IN_DATA({ 24'd0, uart_tx_data }), .PORT_IN_WR({ 3'd0, uart_tx_wr }),
	.PORT_CFG(128'd0), .PORT_IN_FULL(port_in_full), .PORT_STAT(), .PORT_STAT_WR(),
	.RTC_A(8'd0), .RTC_DI(8'd0), .RTC_CS(1'b0), .RTC_WR_N(1'b1), .MATRIX_CMD(matrix_cmd), .MATRIX_CMD_WR(matrix_cmd_wr),
	.DEBUG_ADDR(dbg_addr), .DEBUG_DATA(dbg_data), .RTC_DO(),

	.FT_SPI_ON(ft_spi_on), .FT_VGA_ON(), .FT_RESET(), .FT_SCK(), .FT_MOSI(ft_mosi), .FT_MISO(FT_SPI_MISO),
	.FT_CS_N(ft_cs_n),
	.SD2_SCK(), .SD2_MOSI(sd2_mosi), .SD2_MISO(SD_DO), .SD2_CS_N(sd2_cs_n)
);

assign FT_SPI_CS_N = ft_spi_on ? ft_cs_n : 1'b1;
assign FT_SPI_SCK = ft_spi_on ? mcu_sck_ibufg : 1'b1;
assign FT_SPI_MOSI = ft_spi_on ? ft_mosi : 1'b1;
assign SD_CS_N = sd2_cs_n;
assign SD_DI = sd2_mosi;
assign SD_CLK = mcu_sck_ibufg;

wire sw_reset = sw[0*8];
wire sw_cold = sw[1*8];
wire sw_inverse = sw[2*8];

// the disk image: mounted when the image of slot 0 is not empty. The firmware mounts it after the core
// has started: until then the CPU is held in a cold reset (BootLoad would read an empty card), and every
// mount (another image chosen in the OSD too) is a cold start with the new disk.
reg sd_mounted = 1'b0;
reg [3:0] mnt_rst = 4'd0;
always @(posedge clk_mem) begin
	if (sdc_img_mounted[0]) begin sd_mounted <= sdc_img_size != 64'd0; mnt_rst <= 4'd15; end
	else if (mnt_rst != 4'd0) mnt_rst <= mnt_rst - 4'd1;
end
wire disk_hold = ~sd_mounted | (mnt_rst != 4'd0);

// RS-232 of Oberon: one byte from the host held until Oberon reads it (PORT_OUT_READY low meanwhile)
reg [7:0] rx_byte = 8'd0;
reg rx_full = 1'b0;
wire uart_rx_ack;
always @(posedge clk_mem) begin
	if (port_out_wr[0]) begin rx_byte <= port_out_data[7:0]; rx_full <= 1'b1; end
	else if (uart_rx_ack) rx_full <= 1'b0;
end
assign uart_rx_rdy = rx_full;

// ------------------------------------------------------------------ the machine

wire [15:0] md_o, md_oe_n;
genvar gi;
generate
	for (gi = 0; gi < 16; gi = gi + 1) begin : g_io
		assign MD[gi] = md_oe_n[gi] ? 1'bz : md_o[gi];
	end
endgenerate

wire reset = areset | sw_reset | sw_cold | disk_hold;
wire cold = sw_cold | disk_hold;
wire kbd_wr;
wire [7:0] kbd_data, leds;
wire [9:0] ms_x, ms_y;
wire [2:0] ms_btn;
obe_input input_ (.clk(clk_mem), .reset(areset), .ps2_code(ps2_code), .ps2_wr(ps2_wr & ~ps2_kind),   // set 2 bytes only
	.ms_dx(ms_dx), .ms_dy(ms_dy), .ms_b(ms_b), .ms_wr(ms_wr),
	.kbd_wr(kbd_wr), .kbd_data(kbd_data), .ms_x(ms_x), .ms_y(ms_y), .ms_btn(ms_btn));

wire [23:0] adr;
wire rd, wr, ben, mem_need, ce;
wire [31:0] outbus, ram_q;
wire vid_req, vid_we;
wire [20:0] vid_adr;
wire [5:0] vid_wa;
wire [15:0] vid_wd;

obe_soc #(.CLK_KHZ(92857)) soc (.clk(clk_mem), .ce(ce), .reset(reset), .cold(cold),
	.adr(adr), .rd(rd), .wr(wr), .ben(ben), .outbus(outbus), .ram_q(ram_q), .mem_need(mem_need),
	.swi(8'd0), .btn(4'd0), .leds(leds),
	.kbd_wr(kbd_wr), .kbd_data(kbd_data), .ms_x(ms_x), .ms_y(ms_y), .ms_btn(ms_btn),
	.uart_tx_wr(uart_tx_wr), .uart_tx_data(uart_tx_data), .uart_tx_rdy(~port_in_full[0]),
	.uart_rx_rdy(uart_rx_rdy), .uart_rx_data(rx_byte), .uart_rx_ack(uart_rx_ack),
	.sd_mounted(sd_mounted), .sdc_rd(sdc_rd8[0]), .sdc_wr(sdc_wr8[0]), .sdc_sector(sdc_sector),
	.sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(sdc_error),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr),
	.sdc_byte_in_data(sdc_byte_in_data), .sdc_byte_out_data(sdc_byte_out_data));
assign sdc_rd8[7:1] = 7'd0;
assign sdc_wr8[7:1] = 7'd0;

obe_sram sram (.clk(clk_mem), .reset(reset),
	.adr(adr), .wr(wr), .ben(ben), .outbus(outbus), .mem_need(mem_need), .ce(ce), .ram_q(ram_q),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_we(vid_we), .vid_wa(vid_wa), .vid_wd(vid_wd),
	.MA(MA), .MD_I(MD), .MD_O(md_o), .MD_OE_N(md_oe_n), .MWR_N(MWR_N), .MRD_N(MRD_N));

// ------------------------------------------------------------------ video

wire inverse_65, show_65;
kg_sync #(.W(1), .STAGES(2)) sync_inv (.clk(clk_65), .d(sw_inverse), .q(inverse_65));
// no disk: black (the SRAM holds noise until Oberon draws)
kg_sync #(.W(1), .STAGES(2)) sync_show (.clk(clk_65), .d(sd_mounted), .q(show_65));

wire vid_pix, vid_hs, vid_vs, vid_de;
obe_video video (.clk_pix(clk_65), .inv(inverse_65), .clk(clk_mem),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_we(vid_we), .vid_wa(vid_wa), .vid_wd(vid_wd),
	.de(vid_de), .hs(vid_hs), .vs(vid_vs), .pix(vid_pix));

wire [23:0] osd_rgb;
wire osd_hs, osd_vs, osd_de;
kg_l2_osd_overlay osd (
	.wclk(clk_mem),
	.osd_wr(osd_wr), .osd_waddr(osd_waddr), .osd_wdata(osd_wdata), .osd_en(osd_en),
	.osd_fg(osd_fg), .osd_bg(osd_bg), .osd_alpha(osd_alpha), .osd_px(osd_px), .osd_py(osd_py),
	.osd_pw(osd_pw), .osd_ph(osd_ph), .osd_place(osd_place), .osd_zoom(osd_zoom),
	.icon_on(8'd0), .icon_act(8'd0),
	.clk(clk_65),
	.rgb_i({ 24{vid_pix & show_65} }), .hs_i(vid_hs), .vs_i(vid_vs), .de_i(vid_de),
	.rgb_o(osd_rgb), .hs_o(osd_hs), .vs_o(osd_vs), .de_o(osd_de)
);

// ------------------------------------------------------------------ audio

wire signed [15:0] snd_l, snd_r;
obe_audio audio (
	.clk_a(clk_25),
	.reset(areset_25),
	.adc_bck(ADC_BCK),
	.adc_lrck(ADC_LRCK),
	.adc_dout(ADC_DOUT),
	.snd_l(snd_l),
	.snd_r(snd_r)
);
// the peaks of the mix to the mcu (the LED matrix / FT level meters), in clk_mem of kg_mcu2: snd_* are
// registers of clk_25 of the same PLL (bounded in the ucf)
audio_peaks #(.PERIOD_BITS(20)) peaks (.clk(clk_mem), .audio_l(snd_l), .audio_r(snd_r), .cmd_wr(matrix_cmd_wr), .cmd(matrix_cmd));
// the PCM1808 master clock: 25 MHz = 256 fs
ODDR2 oddr_adc_clk (.Q(ADC_CLK), .C0(clk_25), .C1(~clk_25), .CE(1'b1), .D0(1'b1), .D1(1'b0), .R(1'b0), .S(1'b0));

// no I2S DAC on this board: sigma-delta outputs into an RC filter (offset binary)
kg_sigma_delta_dac dac_l (.clk(clk_25), .reset(areset_25), .din(snd_l ^ 16'h8000), .dout(AUDIO_L));
kg_sigma_delta_dac dac_r (.clk(clk_25), .reset(areset_25), .din(snd_r ^ 16'h8000), .dout(AUDIO_R));

// into clk_65 for HDMI: taken when two samples agree (a sample of 97.7 kHz is steady for 10 us)
reg [31:0] aud_s1 = 32'd0, aud_s2 = 32'd0, aud_65 = 32'd0;
always @(posedge clk_65) begin
	aud_s1 <= { snd_l, snd_r };
	aud_s2 <= aud_s1;
	if (aud_s1 == aud_s2) aud_65 <= aud_s2;
end
// 48 kHz for hdmi_tx on clk_65: + 48 per clock modulo 65000 (exact)
reg [16:0] aud_acc = 17'd0;
reg aud_stb = 1'b0;
reg [23:0] hdmi_l = 24'd0, hdmi_r = 24'd0;
always @(posedge clk_65) begin
	aud_stb <= 1'b0;
	if (aud_acc >= 17'd65000 - 17'd48) begin
		aud_acc <= aud_acc + 17'd48 - 17'd65000;
		aud_stb <= 1'b1;
		hdmi_l <= { aud_65[31:16], 8'd0 };
		hdmi_r <= { aud_65[15:0], 8'd0 };
	end else
		aud_acc <= aud_acc + 17'd48;
end

// ------------------------------------------------------------------ HDMI

reg dvi_only_p = 1'b0;
always @(posedge clk_65)
	dvi_only_p <= dvi_only;

// negative syncs (VESA 1024 x 768 at 60 Hz)
reg hdmi_hs = 1'b1, hdmi_vs = 1'b1, hdmi_de = 1'b0;
reg [23:0] hdmi_rgb = 24'd0;
always @(posedge clk_65) begin
	hdmi_hs <= ~osd_hs;
	hdmi_vs <= ~osd_vs;
	hdmi_de <= osd_de;
	hdmi_rgb <= osd_rgb;
end

// OUTPUT_REG: the TMDS words registered before the serialisers (325 MHz: the path is timed as one clock)
hdmi_tx #(.SAMPLE_FREQ(48000), .OUTPUT_REG(1)) hdmi (
	.clk(clk_65),
	.sclk(clk_ser),
	.sclk_n(clk_ser_n),
	.reset(areset_65),
	.rgb(hdmi_rgb),
	.vsync(hdmi_vs),
	.hsync(hdmi_hs),
	.de(hdmi_de),
	.audio_en(~dvi_only_p),
	.audio_l(hdmi_l),
	.audio_r(hdmi_r),
	.audio_clk(aud_stb),
	.tx_clk_n(TMDS_N[3]),
	.tx_clk_p(TMDS_P[3]),
	.tx_d_n(TMDS_N[2:0]),
	.tx_d_p(TMDS_P[2:0])
);

// ------------------------------------------------------------------ debug

// DEBUG_ADDR: { the LEDs of Oberon (BootLoad: 80 / 82 / 84 at the cold start), 7'd0, disk mounted };
// DEBUG_DATA: the mouse position x
assign dbg_addr = { leds, 7'd0, sd_mounted };
always @(posedge clk_mem) dbg_data <= { 6'd0, ms_x };

endmodule
