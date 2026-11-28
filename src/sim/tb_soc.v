`timescale 1ns / 1ps
`default_nettype none
// Ф1 model: obe_input + obe_soc + obe_sram + obe_video on a model of the board SRAM (2M x 16 asynchronous: the data
// of an address only in the second clock after it changed, else DEAD; /WE low for a clock writes the
// lanes). clk = 75 MHz, clk_pix = 65 MHz (the C++ host, sim_soc.cpp).
module tb_soc (
	input wire clk,
	input wire clk_pix,
	input wire reset,
	output wire [7:0] leds,
	output wire uart_tx_wr,
	output wire [7:0] uart_tx_data,
	input wire ps2_wr,
	input wire [7:0] ps2_code,
	input wire ms_wr,
	input wire [7:0] ms_dx,
	input wire [7:0] ms_dy,
	input wire [7:0] ms_b,
	output wire f12,
	input wire sd_mounted,
	output wire sdc_rd,
	output wire sdc_wr,
	output wire [31:0] sdc_sector,
	input wire sdc_busy,
	input wire sdc_done,
	input wire sdc_byte_in_strobe,
	input wire [8:0] sdc_byte_addr,
	input wire [7:0] sdc_byte_in_data,
	output wire [7:0] sdc_byte_out_data,
	output wire ce_o,
	output wire mem_need_o,
	output wire de,
	output wire hs,
	output wire vs,
	output wire pix,
	output wire [23:0] adr_o,
	output wire [31:0] ram_q_o
);
reg [15:0] sram [0:524287] /*verilator public*/;
wire [20:0] MA;
wire [15:0] MD_O, MD_OE_N;
wire [1:0] MWR_N, MRD_N;
reg [20:0] ma_d = 21'd0;
always @(posedge clk) ma_d <= MA;
wire [15:0] sram_q = MA == ma_d ? sram[MA[18:0]] : 16'hDEAD;
wire [15:0] MD_I = MRD_N == 2'b00 && MD_OE_N == 16'hFFFF ? sram_q : 16'hBEEF;
always @(posedge clk) begin
	if (!MWR_N[0]) sram[MA[18:0]][7:0] <= MD_O[7:0];
	if (!MWR_N[1]) sram[MA[18:0]][15:8] <= MD_O[15:8];
end

wire [23:0] adr;
wire rd, wr, ben, mem_need, ce;
wire [31:0] outbus, ram_q;
wire vid_req, vid_we;
wire [20:0] vid_adr;
wire [5:0] vid_wa;
wire [15:0] vid_wd;
assign ce_o = ce;
assign adr_o = adr;
assign ram_q_o = ram_q;
assign mem_need_o = mem_need;

wire kbd_wr;
wire [7:0] kbd_data;
wire [9:0] ms_x, ms_y;
wire [2:0] ms_btn;
obe_input input_ (.clk(clk), .reset(reset), .ps2_code(ps2_code), .ps2_wr(ps2_wr),
	.ms_dx(ms_dx), .ms_dy(ms_dy), .ms_b(ms_b), .ms_wr(ms_wr),
	.kbd_wr(kbd_wr), .kbd_data(kbd_data), .ms_x(ms_x), .ms_y(ms_y), .ms_btn(ms_btn), .f12(f12));

obe_soc #(.CLK_KHZ(75000)) soc (.clk(clk), .ce(ce), .reset(reset),
	.adr(adr), .rd(rd), .wr(wr), .ben(ben), .outbus(outbus), .ram_q(ram_q), .mem_need(mem_need),
	.swi(8'd0), .btn(4'd0), .leds(leds),
	.kbd_wr(kbd_wr), .kbd_data(kbd_data), .ms_x(ms_x), .ms_y(ms_y), .ms_btn(ms_btn),
	.uart_tx_wr(uart_tx_wr), .uart_tx_data(uart_tx_data), .uart_tx_rdy(1'b1),
	.uart_rx_rdy(1'b0), .uart_rx_data(8'd0), .uart_rx_ack(),
	.sd_mounted(sd_mounted), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr), .sdc_sector(sdc_sector),
	.sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(1'b0),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr),
	.sdc_byte_in_data(sdc_byte_in_data), .sdc_byte_out_data(sdc_byte_out_data));

obe_sram sram_ctl (.clk(clk), .reset(reset),
	.adr(adr), .wr(wr), .ben(ben), .outbus(outbus), .mem_need(mem_need), .ce(ce), .ram_q(ram_q),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_we(vid_we), .vid_wa(vid_wa), .vid_wd(vid_wd),
	.MA(MA), .MD_I(MD_I), .MD_O(MD_O), .MD_OE_N(MD_OE_N), .MWR_N(MWR_N), .MRD_N(MRD_N));

obe_video video (.clk_pix(clk_pix), .inv(1'b0), .clk(clk),
	.vid_req(vid_req), .vid_adr(vid_adr), .vid_we(vid_we), .vid_wa(vid_wa), .vid_wd(vid_wd),
	.de(de), .hs(hs), .vs(vs), .pix(pix));
endmodule
