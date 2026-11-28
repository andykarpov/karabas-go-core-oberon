`timescale 1ns / 1ps
`default_nettype none
/*
 obe_sd.v
 The SD card of Project Oberon (docs/PLAN.md, decision 5) at the level of the SPI register of RISC5Top
 (FFFFD0 data / FFFFD4 control): it takes the place of SPI.v and of the card. A start sends one byte
 (slow) or one word (fast: 4 bytes, the low byte first, as SPI.v) and the card's answer comes back in
 rx, one clock per byte (the original: 96 clocks a fast word). The card is an SDHC card in SPI mode
 with only the commands of BootLoad / Kernel: CMD0, CMD8, CMD55 + ACMD41, CMD16, CMD58 (CCS = 1),
 CMD17 (read a block), CMD24 (write a block); any other answers R1 = 04 (illegal command).

 The blocks are the sectors of an image file, through the block port of kg_l2_img (one slot):
 card block OFS (0x80002, the FSoffset of Kernel + 2 = the first block of the file system) is block 0
 of the file, as the compact images of oberon-risc-emu (disk.c: first word 0x9B1EA38D). Blocks below
 OFS, or no image mounted: reads give zeros, writes are dropped.
 - read: sdc_rd held until sdc_busy (taken), then the sector comes in (sdc_byte_in_strobe / addr /
   data) into the buffer, sdc_done ends it: until then the card answers FF, then the token FE, the
   512 bytes and two CRC bytes FF.
 - write: after CMD24 the host sends FE, 512 bytes, 2 CRC bytes; the card answers 05 (accepted) and
   then 00 (busy) to the selected card until sdc_done of the write (sdc_wr held until sdc_busy);
   sdc_byte_out_data is the byte of sdc_byte_addr a clock after it (a register: kg_l2_img OUT_LATENCY 2,
   counted from the clock that loads its address register).
 sel = spiCtrl[0] (card 0 selected): not selected, the card answers FF and a command half sent is
 dropped.
*/
module obe_sd #(
	parameter [31:0] OFS = 32'h00080002
) (
	input wire clk,
	input wire reset,
	// the SPI register (start: one clock)
	input wire start,
	input wire fast,
	input wire sel,
	input wire [31:0] tx,
	output wire [31:0] rx,
	output reg rdy = 1'b1,
	// the image (kg_l2_img, one slot)
	input wire mounted,
	output reg sdc_rd = 1'b0,
	output reg sdc_wr = 1'b0,
	output reg [31:0] sdc_sector = 32'd0,
	input wire sdc_busy,
	input wire sdc_done,
	input wire sdc_error,
	input wire sdc_byte_in_strobe,
	input wire [8:0] sdc_byte_addr,
	input wire [7:0] sdc_byte_in_data,
	output wire [7:0] sdc_byte_out_data
);

localparam S_CMD = 3'd0, S_RD = 3'd1, S_WTOK = 3'd2, S_WDAT = 3'd3;

reg [2:0] st = S_CMD;
reg [31:0] sh = 32'hffffffff;   // the bytes to send, byte 0 first
reg [31:0] rr = 32'hffffffff;   // the answers, byte k in bits 8k+7..8k
reg [1:0] idx = 2'd0, last = 2'd0;
reg slow = 1'b1;

reg [2:0] pcnt = 3'd0;          // command bytes taken (0: none)
reg [5:0] cmd = 6'd0;
reg [31:0] arg = 32'd0;
reg acmd = 1'b0, ready = 1'b0;
reg [47:0] resp = 48'hffffffffffff;   // queued answer bytes, the top byte first
reg [2:0] rcnt = 3'd0;
reg [9:0] dcnt = 10'd0;

reg blk_req = 1'b0, blk_taken = 1'b0, blk_wr = 1'b0, blk_zero = 1'b0, blk_ok = 1'b0;
reg [31:0] lba = 32'd0;

reg [7:0] buffer [0:511];       // distributed RAM: one write port, two read ports
reg [7:0] out_q = 8'd0;
reg hw_we = 1'b0;               // a byte of the host's write, written a clock later
reg [8:0] hw_a = 9'd0;
reg [7:0] hw_d = 8'd0;

always @(posedge clk) begin
	if (sdc_byte_in_strobe) buffer[sdc_byte_addr] <= sdc_byte_in_data;
	else if (hw_we) buffer[hw_a] <= hw_d;
	out_q <= buffer[sdc_byte_addr];
end
assign sdc_byte_out_data = out_q;

assign rx = slow ? { 24'd0, rr[7:0] } : rr;

wire [7:0] b = idx == 2'd0 ? sh[7:0] : idx == 2'd1 ? sh[15:8] : idx == 2'd2 ? sh[23:16] : sh[31:24];
wire [31:0] arg_n = { arg[23:0], b };     // the argument after its 4th byte
wire wr_busy = blk_req && blk_wr;         // a write not done yet
wire [7:0] rd_byte = blk_zero ? 8'd0 : buffer[dcnt[8:0] - 9'd1];

// the answer to this byte and the state after it
reg [7:0] a;
always @(posedge clk) begin
	// the block port: a request held until taken, the end with sdc_done
	if (blk_req && !blk_taken && sdc_busy) begin blk_taken <= 1'b1; sdc_rd <= 1'b0; sdc_wr <= 1'b0; end
	if (blk_req && blk_taken && sdc_done) begin blk_req <= 1'b0; blk_ok <= 1'b1; end
	hw_we <= 1'b0;

	if (reset) begin
		st <= S_CMD; pcnt <= 3'd0; rcnt <= 3'd0; acmd <= 1'b0; ready <= 1'b0; rdy <= 1'b1;
	end else if (start) begin
		sh <= tx; rr <= 32'hffffffff; idx <= 2'd0; last <= fast ? 2'd3 : 2'd0; slow <= !fast; rdy <= 1'b0;
	end else if (!rdy) begin
		a = 8'hff;
		if (!sel) begin
			pcnt <= 3'd0;
		end else if (rcnt != 3'd0) begin
			a = resp[47:40]; resp <= { resp[39:0], 8'hff }; rcnt <= rcnt - 3'd1;
			if (st == S_WTOK && b == 8'hfe) begin st <= S_WDAT; dcnt <= 10'd0; end
		end else case (st)
		S_CMD: begin
			a = wr_busy ? 8'h00 : 8'hff;
			if (pcnt == 3'd0) begin
				if (b[7:6] == 2'b01) begin cmd <= b[5:0]; pcnt <= 3'd1; end
			end else if (pcnt != 3'd5) begin
				arg <= arg_n; pcnt <= pcnt + 3'd1;
			end else begin   // the CRC byte: do the command
				pcnt <= 3'd0;
				acmd <= cmd == 6'd55;
				rcnt <= 3'd2;
				resp <= { 8'hff, 8'h00, 32'hffffffff };
				case (cmd)
				6'd0: begin resp <= { 8'hff, 8'h01, 32'hffffffff }; ready <= 1'b0; end
				6'd8: begin resp <= { 8'hff, 8'h01, 32'h000001aa }; rcnt <= 3'd6; end
				6'd55: resp <= { 8'hff, ready ? 8'h00 : 8'h01, 32'hffffffff };
				6'd41: if (acmd) ready <= 1'b1; else resp <= { 8'hff, 8'h04, 32'hffffffff };
				6'd16: ;
				6'd58: begin resp <= { 8'hff, 8'h00, 32'hc0ff8000 }; rcnt <= 3'd6; end
				6'd17: begin
					st <= S_RD; dcnt <= 10'd0; lba <= arg; blk_ok <= 1'b0;
					if (mounted && arg >= OFS) begin
						blk_req <= 1'b1; blk_taken <= 1'b0; blk_wr <= 1'b0; blk_zero <= 1'b0;
						sdc_sector <= arg - OFS; sdc_rd <= 1'b1;
					end else begin blk_zero <= 1'b1; blk_ok <= 1'b1; end
				end
				6'd24: begin st <= S_WTOK; lba <= arg; end
				default: resp <= { 8'hff, 8'h04, 32'hffffffff };
				endcase
			end
		end
		S_RD: if (blk_ok) begin
			a = dcnt == 10'd0 ? 8'hfe : dcnt <= 10'd512 ? rd_byte : 8'hff;
			dcnt <= dcnt + 10'd1;
			if (dcnt == 10'd514) st <= S_CMD;
		end
		S_WTOK: if (b == 8'hfe) begin st <= S_WDAT; dcnt <= 10'd0; end
		S_WDAT: begin
			if (dcnt < 10'd512) begin hw_we <= 1'b1; hw_a <= dcnt[8:0]; hw_d <= b; end
			dcnt <= dcnt + 10'd1;
			if (dcnt == 10'd513) begin
				st <= S_CMD;
				resp <= { 8'h05, 40'hffffffffff }; rcnt <= 3'd1;
				if (mounted && lba >= OFS) begin
					blk_req <= 1'b1; blk_taken <= 1'b0; blk_wr <= 1'b1; blk_zero <= 1'b0;
					sdc_sector <= lba - OFS; sdc_wr <= 1'b1;
				end
			end
		end
		default: st <= S_CMD;
		endcase
		case (idx)
		2'd0: rr[7:0] <= a;
		2'd1: rr[15:8] <= a;
		2'd2: rr[23:16] <= a;
		default: rr[31:24] <= a;
		endcase
		idx <= idx + 2'd1;
		if (idx == last) rdy <= 1'b1;
	end
end

endmodule
