`timescale 1ns / 1ps
`default_nettype none
/*
 obe_video.v
 The display of Project Oberon (as VID60.v, NW / PR 2014-2018): 1024 x 768 monochrome at 60 Hz, VESA timing
 (65 MHz pixel clock: 1344 x 806, front porch 24 / 3, sync 136 / 6; VESA: both negative, here hs / vs
 are high active for the OSD overlay, the top inverts them), the frame in the RAM
 at 0E7F00H: line y (0 = bottom) at 0E7F00H + 128 y, 32 pixels a word, the leftmost in bit 0. The top
 screen row r is y = 767 - r.
 The line buffer (2 lines x 64 halfwords, written in clk by obe_sram, read in clk_pix) is filled one line
 ahead: at the start of row r (and in the last line of the frame for row 0) the next row is asked
 (a toggle crossing into clk: vid_req one clock, vid_adr steady over the whole line: TIG in the ucf).
 inv: white on black (0, Oberon's default as the original with swi[7] = 0) or inverted.
 Outputs (clk_pix): de, hs, vs, pix (1 = white), one clock after the counters.
*/
module obe_video (
	input wire clk_pix,
	input wire inv,
	// line requests to obe_sram (clk)
	input wire clk,
	output reg vid_req = 1'b0,
	output reg [20:0] vid_adr = 21'd0,
	input wire vid_we,
	input wire [5:0] vid_wa,
	input wire [15:0] vid_wd,
	// video (clk_pix)
	output reg de = 1'b0,
	output reg hs = 1'b0,
	output reg vs = 1'b0,
	output reg pix = 1'b0
);

localparam H_TOTAL = 1344, H_SYNC0 = 1024 + 24, H_SYNC1 = 1024 + 24 + 136;
localparam V_TOTAL = 806, V_SYNC0 = 768 + 3, V_SYNC1 = 768 + 3 + 6;
localparam [20:0] FB_HW = 21'h73F80;   // halfword address of 0E7F00H

reg [10:0] hcnt = 11'd0;
reg [9:0] vcnt = 10'd0;

// the next row to fetch and its buffer half
reg [9:0] nrow = 10'd0;
reg req_t = 1'b0;
reg nbuf = 1'b0;
reg [20:0] nadr = 21'd0;

always @(posedge clk_pix) begin
	hcnt <= hcnt == H_TOTAL - 1 ? 11'd0 : hcnt + 11'd1;
	if (hcnt == H_TOTAL - 1) vcnt <= vcnt == V_TOTAL - 1 ? 10'd0 : vcnt + 10'd1;
	if (hcnt == 11'd0 && (vcnt < 10'd767 || vcnt == V_TOTAL - 1)) begin
		// ask for row nrow = vcnt + 1 (row 0 in the last line)
		nrow = vcnt == V_TOTAL - 1 ? 10'd0 : vcnt + 10'd1;
		nadr <= FB_HW + { 5'd0, 10'd767 - nrow, 6'd0 };
		nbuf <= nrow[0];
		req_t <= ~req_t;
	end
end

// clk side: the toggle through two flip-flops, the address taken with it (steady for a line)
reg [2:0] req_s = 3'd0;
reg wbuf = 1'b0;
always @(posedge clk) begin
	req_s <= { req_s[1:0], req_t };
	vid_req <= req_s[2] ^ req_s[1];
	if (req_s[2] ^ req_s[1]) begin vid_adr <= nadr; wbuf <= nbuf; end
end

// line buffer: 128 x 16, write clk, read clk_pix
reg [15:0] lbuf [0:127];
always @(posedge clk) if (vid_we) lbuf[{ wbuf, vid_wa }] <= vid_wd;

reg [15:0] q = 16'd0;
reg [3:0] bit1 = 4'd0;
reg de1 = 1'b0, hs1 = 1'b0, vs1 = 1'b0;
wire active = hcnt < 11'd1024 && vcnt < 10'd768;
always @(posedge clk_pix) begin
	// stage 1: the halfword of this pixel
	q <= lbuf[{ vcnt[0], hcnt[9:4] }];
	bit1 <= hcnt[3:0];
	de1 <= active;
	hs1 <= hcnt >= H_SYNC0 && hcnt < H_SYNC1;
	vs1 <= vcnt >= V_SYNC0 && vcnt < V_SYNC1;
	// stage 2: the pixel
	pix <= de1 & (q[bit1] ^ inv);
	de <= de1;
	hs <= hs1;
	vs <= vs1;
end

endmodule
