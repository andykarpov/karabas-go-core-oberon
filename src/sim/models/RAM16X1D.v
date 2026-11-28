`timescale 1ns / 1ps
// Behavioural model of the Spartan-6 RAM16X1D for Verilator (our own, not the Xilinx unisim)
module RAM16X1D #(parameter [15:0] INIT = 16'h0000) (
	output wire DPO, SPO,
	input wire A0, A1, A2, A3, D, DPRA0, DPRA1, DPRA2, DPRA3, WCLK, WE);
reg [15:0] m = INIT;
always @(posedge WCLK) if (WE) m[{A3, A2, A1, A0}] <= D;
assign SPO = m[{A3, A2, A1, A0}];
assign DPO = m[{DPRA3, DPRA2, DPRA1, DPRA0}];
endmodule
