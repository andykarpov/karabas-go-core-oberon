`timescale 1ns / 1ps // 32-bit PROM initialised from hex file  PDR 23.12.13

module PROM #(parameter FILE = "rtl/oberon/prom.mem")  // karabas: FILE
 (input clk,
  input [8:0] adr,
  output reg [31:0] data);
  
reg [31:0] mem [511: 0];
initial $readmemh(FILE, mem);  // karabas: FILE (was "../prom.mem")
always @(posedge clk) data <= mem[adr];

endmodule

