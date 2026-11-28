`timescale 1ns / 1ps
`default_nettype none
// Ф0 model: obe_soc on an ideal 32-bit RAM of 1 MB (the word read at once). A CPU clock (ce) takes
// RD_CLKS clocks when it reads the RAM, WR_CLKS when it writes it, ELSE_CLKS otherwise (mem_need = 0).
// The original: clk 50 MHz, 2 / 2 / 2 (the CPU at 25 MHz). The 16-bit SRAM at 75 MHz (PLAN.md): 6 / 7 / 3.
// The disk image is served by the C++ host (sim_oberon.cpp) on the kg_l2_img block port.
module tb_oberon #(parameter CLK_KHZ = 50000, RD_CLKS = 2, WR_CLKS = 2, ELSE_CLKS = 2) (
	input wire clk,
	input wire reset,
	input wire cold,
	output wire [7:0] leds,
	output wire uart_tx_wr,
	output wire [7:0] uart_tx_data,
	input wire kbd_wr,
	input wire [7:0] kbd_data,
	input wire [9:0] ms_x,
	input wire [9:0] ms_y,
	input wire [2:0] ms_btn,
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
	output wire mem_need_o
);
reg [31:0] ram [0:262143] /*verilator public*/;
wire [23:0] adr;
wire rd, wr, ben, mem_need;
reg [7:0] div = 8'd0;
wire [7:0] clks = !mem_need ? ELSE_CLKS : wr ? WR_CLKS : RD_CLKS;
wire ce = div == clks - 8'd1;
always @(posedge clk) div <= ce ? 8'd0 : div + 8'd1;
assign ce_o = ce;

wire [31:0] outbus;
wire [31:0] ram_q = ram[adr[19:2]];
assign mem_need_o = mem_need;

always @(posedge clk) if (ce && wr && mem_need) begin
	if (!ben) ram[adr[19:2]] <= outbus;
	else case (adr[1:0])
		2'd0: ram[adr[19:2]][7:0] <= outbus[7:0];
		2'd1: ram[adr[19:2]][15:8] <= outbus[15:8];
		2'd2: ram[adr[19:2]][23:16] <= outbus[23:16];
		default: ram[adr[19:2]][31:24] <= outbus[31:24];
	endcase
end

obe_soc #(.CLK_KHZ(CLK_KHZ)) soc (.clk(clk), .ce(ce), .reset(reset), .cold(cold),
	.adr(adr), .rd(rd), .wr(wr), .ben(ben), .outbus(outbus), .ram_q(ram_q), .mem_need(mem_need),
	.swi(8'd0), .btn(4'd0), .leds(leds),
	.kbd_wr(kbd_wr), .kbd_data(kbd_data), .ms_x(ms_x), .ms_y(ms_y), .ms_btn(ms_btn),
	.uart_tx_wr(uart_tx_wr), .uart_tx_data(uart_tx_data), .uart_tx_rdy(1'b1),
	.uart_rx_rdy(1'b0), .uart_rx_data(8'd0), .uart_rx_ack(),
	.sd_mounted(sd_mounted), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr), .sdc_sector(sdc_sector),
	.sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(1'b0),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr),
	.sdc_byte_in_data(sdc_byte_in_data), .sdc_byte_out_data(sdc_byte_out_data));
endmodule
