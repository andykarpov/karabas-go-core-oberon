`timescale 1ns / 1ps
`default_nettype none
/*
 obe_sram.v
 The RAM of Project Oberon (1 MB, 32-bit words) in the board's SRAM (two 2M x 8 chips = 2M x 16, 10 ns,
 asynchronous; MD[7:0] / MWR_N[0] the low byte), and the clock enable of the CPU (docs/PLAN.md Ф1).
 The pin cycle is the one of mm_sram / doom_sram (core-maximite / core-doom), at clk = 75 MHz:
 MA / MD / MWR_N / MRD_N out of IOB flip-flops, MD into an IOB flip-flop; a halfword read in two
 clocks, a halfword write in three (address and data held a clock around /WE).

 A CPU clock = the clocks from one ce to the next. ce is a register, high in the last clock of a
 CPU clock; the CPU registers change at its end. The CPU outputs (adr, wr, ben, outbus, mem_need)
 come from its registers through logic, so they are taken ADR_CLKS + 1 clocks after the ce
 (multicycle from the CPU registers, ucf), in clock ADR_CLKS of the CPU clock:
   - no RAM (PROM, I/O, a mul / div / fp stall): ce in the next clock: ADR_CLKS + 2 clocks
     (the PROM block RAM and the I/O read register of obe_soc take the address at the same edge);
   - RAM read: the low halfword (2 clocks), the high halfword (2 clocks), ce in the clock after
     the high one is in md_in: ram_q = {md_in, lo} goes to the CPU in that clock (one-clock path);
     ADR_CLKS + 6 clocks;
   - RAM write: a halfword per 3 clocks (a byte: one, the halfword adr[1], the lane adr[0]),
     ce in the third clock of the last one: ADR_CLKS + 4 / + 7 clocks (a byte / a word).
 With ADR_CLKS = 1: no RAM 3, read 7, byte write 5, word write 8 clocks.
 Video: a request (vid_req, one clock) for 64 halfwords from halfword address vid_adr (one display
 line) is served at the start of the next CPU clock (before the CPU outputs are taken), 2 clocks a
 halfword: vid_we / vid_wa / vid_wd into the line buffer of obe_video.
 RAM byte address a (0..FFFFF) = halfwords MA = a[19:1] (MA[20] = 0: the upper 2 MB unused).
*/
module obe_sram #(
	parameter ADR_CLKS = 1   // >= 1
) (
	input wire clk,
	input wire reset,
	// CPU (obe_soc)
	input wire [23:0] adr,
	input wire wr,
	input wire ben,
	input wire [31:0] outbus,
	input wire mem_need,
	output reg ce = 1'b0,
	output wire [31:0] ram_q,
	// video
	input wire vid_req,
	input wire [20:0] vid_adr,
	output reg vid_we = 1'b0,
	output reg [5:0] vid_wa = 6'd0,
	output reg [15:0] vid_wd = 16'd0,
	// pins (the top makes the tristate of MD)
	output wire [20:0] MA,
	input wire [15:0] MD_I,
	output wire [15:0] MD_O,
	output wire [15:0] MD_OE_N,
	output wire [1:0] MWR_N,
	output wire [1:0] MRD_N
);

(* IOB = "TRUE" *) reg [20:0] ma_r = 21'd0;
(* IOB = "TRUE" *) reg [1:0] mwr_r = 2'b11;
(* IOB = "TRUE" *) reg [1:0] mrd_r = 2'b00;
(* IOB = "TRUE" *) reg [15:0] md_out = 16'd0;
(* IOB = "TRUE", equivalent_register_removal = "no" *) reg [15:0] md_oe_n = 16'hFFFF;
(* IOB = "TRUE" *) reg [15:0] md_in = 16'd0;

assign MA = ma_r;
assign MWR_N = mwr_r;
assign MRD_N = mrd_r;
assign MD_O = md_out;
assign MD_OE_N = md_oe_n;

localparam [3:0] S_START = 4'd0, S_WAIT = 4'd1, S_RD = 4'd2, S_W1 = 4'd3, S_W2 = 4'd4, S_W3 = 4'd5,
	S_CE = 4'd6, S_VID = 4'd7;

reg [3:0] st = S_START;
reg [3:0] wcnt = 4'd0;
reg [15:0] lo = 16'd0;
reg [1:0] ph = 2'd0;          // read: 0 / 1 the low halfword, 2 / 3 the high one
reg [31:0] q_dat = 32'd0;
reg [1:0] q_lanes_hi = 2'b00; // write: the lanes of the high halfword still to write
reg [1:0] q_lanes = 2'b00;    // write: the lanes of the halfword being written

reg vid_pend = 1'b0;
reg [20:0] v_adr = 21'd0;
reg [6:0] v_n = 7'd0;         // halfwords whose address went out
reg v_ph = 1'b0;

assign ram_q = { md_in, lo };

always @(posedge clk) begin
	md_in <= MD_I;
	ce <= 1'b0;
	vid_we <= 1'b0;
	if (vid_req) begin vid_pend <= 1'b1; v_adr <= vid_adr; end

	if (reset) begin
		st <= S_CE;   // the clock with ce, then a whole CPU clock
		mwr_r <= 2'b11; md_oe_n <= 16'hFFFF; mrd_r <= 2'b00;
		ce <= 1'b1;   // the CPU takes its reset
	end else case (st)
	// clock 0 of a CPU clock: the video first, else wait for the CPU outputs
	S_START: begin
		md_oe_n <= 16'hFFFF; mrd_r <= 2'b00;
		if (vid_pend) begin
			ma_r <= v_adr; v_n <= 7'd1; v_ph <= 1'b0; st <= S_VID;
		end else begin
			st <= S_WAIT; wcnt <= 4'd1;
		end
	end
	S_WAIT: if (wcnt != ADR_CLKS) wcnt <= wcnt + 4'd1; else begin
		// clock ADR_CLKS: take the CPU outputs at its end
		if (!mem_need) begin
			ce <= 1'b1; st <= S_CE;
		end else if (!wr) begin
			ma_r <= { 1'b0, adr[19:2], 1'b0 }; ph <= 2'd0; st <= S_RD;
		end else begin
			q_dat <= outbus;
			md_oe_n <= 16'h0000; mrd_r <= 2'b11;
			if (ben) begin
				ma_r <= { 1'b0, adr[19:1] };
				md_out <= adr[1] ? outbus[31:16] : outbus[15:0];
				q_lanes <= adr[0] ? 2'b10 : 2'b01;
				q_lanes_hi <= 2'b00;
			end else begin
				ma_r <= { 1'b0, adr[19:2], 1'b0 };
				md_out <= outbus[15:0];
				q_lanes <= 2'b11;
				q_lanes_hi <= 2'b11;
			end
			st <= S_W1;
		end
	end
	// the address of the low halfword out in ph 0 / 1, md_in takes it at the end of ph 1; the high one
	// in ph 2 / 3; ce in the next clock (ram_q = {md_in, lo} then)
	S_RD: begin
		ph <= ph + 2'd1;
		if (ph == 2'd1) ma_r[0] <= 1'b1;
		if (ph == 2'd2) lo <= md_in;
		if (ph == 2'd3) begin ce <= 1'b1; st <= S_CE; end
	end
	S_W1: begin mwr_r <= ~q_lanes; st <= S_W2; end
	S_W2: begin
		mwr_r <= 2'b11; st <= S_W3;
		if (q_lanes_hi == 2'b00) ce <= 1'b1;   // the last halfword: the CPU clock ends with W3
	end
	S_W3: begin
		// address and data held this clock after /WE
		if (q_lanes_hi != 2'b00) begin
			ma_r[0] <= 1'b1; md_out <= q_dat[31:16]; q_lanes <= q_lanes_hi; q_lanes_hi <= 2'b00;
			st <= S_W1;
		end else
			st <= S_START;   // MD released in S_START
	end
	// the clock with ce high: the next CPU clock starts after it
	S_CE: begin
		md_oe_n <= 16'hFFFF; mrd_r <= 2'b00;
		st <= S_START;
	end
	// video: a halfword every two clocks; md_in holds halfword n-1 in the clock after its second
	S_VID: begin
		v_ph <= ~v_ph;
		if (v_ph) begin
			if (v_n != 7'd64) ma_r <= ma_r + 21'd1;
			v_n <= v_n + 7'd1;
		end
		if (!v_ph && v_n != 7'd1) begin
			vid_we <= 1'b1; vid_wa <= v_n[5:0] - 6'd2; vid_wd <= md_in;
			if (v_n == 7'd65) begin vid_pend <= 1'b0; st <= S_START; end
		end
	end
	default: st <= S_START;
	endcase
end

endmodule
