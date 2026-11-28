`timescale 1ns / 1ps
`default_nettype none
/*
 obe_input.v
 Keyboard and mouse of the firmware (kg_mcu2) for the Oberon registers of obe_soc (docs/PLAN.md, decision 6):
 - keyboard: the PS/2 set 2 bytes (ps2_wr only for set 2: PS2_KIND 0, the top filters) go to the FIFO
   of obe_soc unchanged (Input.Mod decodes F0 / E0, Shift, Ctrl). Left Alt (11, not after E0) held =
   the middle mouse button (as oberon-risc-emu), for mice without one. F12 (07) make = f12 one clock
   (the top: the warm reset of Oberon, as the reset button of the original board).
 - mouse: a report (ms_wr) brings dx / dy (signed, dy positive down) and buttons (bit 0 left, 1 right,
   2 middle); the position (x 0..1023 right, y 0..767 up, as MousePM counts them) is clamped to the
   screen (MousePM wraps 10 bits; Oberon clamps only y). Start: the centre.
 ms_btn = {left, middle, right} (MousePM {rx[1], rx[3], rx[2]}: Input.Mod keys {2} left, {1} middle).
*/
module obe_input (
	input wire clk,
	input wire reset,
	input wire [7:0] ps2_code,
	input wire ps2_wr,
	input wire [7:0] ms_dx,
	input wire [7:0] ms_dy,
	input wire [7:0] ms_b,
	input wire ms_wr,
	output wire kbd_wr,
	output wire [7:0] kbd_data,
	output reg [9:0] ms_x = 10'd512,
	output reg [9:0] ms_y = 10'd384,
	output wire [2:0] ms_btn,
	output reg f12 = 1'b0
);

assign kbd_wr = ps2_wr;
assign kbd_data = ps2_code;

reg brk = 1'b0, ext = 1'b0, lalt = 1'b0;
reg [2:0] btn = 3'd0;
always @(posedge clk) begin
	f12 <= 1'b0;
	if (reset) begin
		brk <= 1'b0; ext <= 1'b0; lalt <= 1'b0;
	end else if (ps2_wr) begin
		if (ps2_code == 8'hF0) brk <= 1'b1;
		else if (ps2_code == 8'hE0) ext <= 1'b1;
		else begin
			if (ps2_code == 8'h11 && !ext) lalt <= !brk;
			if (ps2_code == 8'h07 && !brk) f12 <= 1'b1;
			brk <= 1'b0; ext <= 1'b0;
		end
	end
end

wire signed [11:0] nx = $signed({ 2'b00, ms_x }) + $signed({ {4{ms_dx[7]}}, ms_dx });
wire signed [11:0] ny = $signed({ 2'b00, ms_y }) - $signed({ {4{ms_dy[7]}}, ms_dy });
always @(posedge clk) if (ms_wr) begin
	ms_x <= nx < 0 ? 10'd0 : nx > 1023 ? 10'd1023 : nx[9:0];
	ms_y <= ny < 0 ? 10'd0 : ny > 767 ? 10'd767 : ny[9:0];
	btn <= { ms_b[0], ms_b[2], ms_b[1] };
end
assign ms_btn = btn | { 1'b0, lalt, 1'b0 };

endmodule
