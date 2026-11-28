`timescale 1ns / 1ps
`default_nettype none
/*
 obe_soc.v
 The Project Oberon machine of RISC5Top.v (NW 14.6.2018) without the memory, the video and the board
 devices: RISC5 + PROM + the I/O registers, in one clock domain (clk) with a clock enable of the CPU (ce,
 from the memory controller: one CPU clock per ce). The I/O registers follow RISC5Top (word addresses):
   0  FFFFC0  R milliseconds (counted in clk: CLK_KHZ clocks a millisecond; the interrupt each ms)
   1  FFFFC4  R {btn, swi}            W LEDs
   2  FFFFC8  R RS-232 data            W RS-232 data (start)        -> uart_* (the USB CDC)
   3  FFFFCC  R {rdyTx, rdyRx}         W bit rate (ignored)
   4  FFFFD0  R SPI data               W SPI data (start)           -> obe_sd
   5  FFFFD4  R SPI ready              W SPI control: bit 0 card 0, bit 1 network, bit 2 fast, bit 3 NEN
   6  FFFFD8  R {3'b0, rdyKbd, mouse}  mouse = {1, btns[2:0], 2'b0, y[9:0], 2'b0, x[9:0]} (MousePM)
   7  FFFFDC  R keyboard data (taken by the read)              <- kbd_* (PS/2 set 2 bytes, a FIFO)
   8  FFFFE0  R/W GPIO data (no GPIO: reads 0)   9  FFFFE4  GPIO tri-state control
 Memory: the CPU address and controls are steady between two ce; ram_q must hold the word of adr[19:2]
 at the ce that ends the cycle (rd), a write (wr: outbus, ben = a byte, the lane adr[1:0]) is done by the
 controller during the cycle. mem_need: this CPU cycle uses the RAM (not a stall of mul / div / fp, not
 I/O, not a fetch from the PROM). The PROM and the I/O read data (io_q) are registers taking the
 address every clock: the clock with ce must come at least one clock after the address is steady.
 reset (clk, active high) must last over a ce. The register file keeps its contents over a reset (as on
 the original board: a reset with LNK # 0 is the warm start of BootLoad = abort to the Oberon loop);
 cold with reset writes 0 into R15 (LNK) during the reset: the cold start (the disk is loaded again).
 After power-up the register file is 0 (the cold start).
*/
module obe_soc #(
	parameter CLK_KHZ = 75000,
	parameter PROM_FILE = "rtl/oberon/prom.mem"
) (
	input wire clk,
	input wire ce,
	input wire reset,
	input wire cold,            // with reset: a cold start (LNK = 0: BootLoad loads the disk again)
	// memory
	output wire [23:0] adr,
	output wire rd,
	output wire wr,
	output wire ben,
	output wire [31:0] outbus,
	input wire [31:0] ram_q,
	output wire mem_need,
	// board
	input wire [7:0] swi,
	input wire [3:0] btn,
	output reg [7:0] leds = 8'd0,
	// keyboard: bytes of PS/2 set 2
	input wire kbd_wr,
	input wire [7:0] kbd_data,
	// mouse: position and buttons {left, middle, right} as MousePM {rx[1], rx[3], rx[2]}
	input wire [9:0] ms_x,
	input wire [9:0] ms_y,
	input wire [2:0] ms_btn,
	// RS-232
	output wire uart_tx_wr,
	output wire [7:0] uart_tx_data,
	input wire uart_tx_rdy,
	input wire uart_rx_rdy,
	input wire [7:0] uart_rx_data,
	output wire uart_rx_ack,
	// the disk image (kg_l2_img, one slot)
	input wire sd_mounted,
	output wire sdc_rd,
	output wire sdc_wr,
	output wire [31:0] sdc_sector,
	input wire sdc_busy,
	input wire sdc_done,
	input wire sdc_error,
	input wire sdc_byte_in_strobe,
	input wire [8:0] sdc_byte_addr,
	input wire [7:0] sdc_byte_in_data,
	output wire [7:0] sdc_byte_out_data
);

wire [31:0] inbus, codebus, romout, spiRx;
wire [3:0] iowadr = adr[5:2];
wire ioenb = adr[23:6] == 18'h3FFFF;
wire rom = adr[23:14] == 10'h3FF;
wire mstall, spiRdy;
reg irq = 1'b0;

// the reset of the CPU ends at a ce, so that the first CPU clock after it is a whole one (the PROM
// answers a clock after its address)
reg cpu_rst = 1'b1;
always @(posedge clk) if (reset) cpu_rst <= 1'b1; else if (ce) cpu_rst <= 1'b0;

RISC5 riscx (.clk(clk), .ce(ce), .cold(cold & cpu_rst), .rst(~cpu_rst), .irq(irq), .stallX(1'b0),
	.rd(rd), .wr(wr), .ben(ben), .adr(adr), .codebus(codebus), .inbus(inbus),
	.outbus(outbus), .mstall(mstall));

PROM #(.FILE(PROM_FILE)) PM (.clk(clk), .adr(adr[10:2]), .data(romout));

assign mem_need = ~mstall & ~ioenb & ~rom;

// the milliseconds and the interrupt (held until the CPU has seen it at a ce)
localparam [16:0] LIMIT = CLK_KHZ - 1;
reg [16:0] cnt0 = 17'd0;
reg [31:0] cnt1 = 32'd0;
wire limit = cnt0 == LIMIT;
always @(posedge clk) begin
	cnt0 <= limit ? 17'd0 : cnt0 + 17'd1;
	cnt1 <= cnt1 + { 31'd0, limit };
	if (limit) irq <= 1'b1; else if (ce) irq <= 1'b0;
end

// keyboard FIFO (16 bytes)
reg [7:0] kfifo [0:15];
reg [3:0] kwp = 4'd0, krp = 4'd0;
wire rdyKbd = kwp != krp;
wire doneKbd = ce & rd & ioenb & (iowadr == 4'd7);
always @(posedge clk) begin
	if (kbd_wr && (kwp + 4'd1) != krp) begin kfifo[kwp] <= kbd_data; kwp <= kwp + 4'd1; end
	if (doneKbd && rdyKbd) krp <= krp + 4'd1;
	if (reset) krp <= kwp;
end
wire [7:0] dataKbd = kfifo[krp];
wire [27:0] dataMs = { 1'b1, ms_btn, 2'b00, ms_y, 2'b00, ms_x };

// I/O writes at ce
reg [3:0] spiCtrl = 4'd0;
reg [7:0] gpoc = 8'd0;
wire iow = ce & wr & ioenb;
always @(posedge clk) begin
	if (reset) begin leds <= 8'd0; spiCtrl <= 4'd0; gpoc <= 8'd0; end
	else if (iow) case (iowadr)
		4'd1: leds <= outbus[7:0];
		4'd5: spiCtrl <= outbus[3:0];
		4'd9: gpoc <= outbus[7:0];
		default: ;
	endcase
end

assign uart_tx_wr = iow & (iowadr == 4'd2);
assign uart_tx_data = outbus[7:0];
assign uart_rx_ack = ce & rd & ioenb & (iowadr == 4'd2);

obe_sd sd (.clk(clk), .reset(reset),
	.start(iow & (iowadr == 4'd4)), .fast(spiCtrl[2]), .sel(spiCtrl[0]), .tx(outbus), .rx(spiRx), .rdy(spiRdy),
	.mounted(sd_mounted), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr), .sdc_sector(sdc_sector),
	.sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(sdc_error),
	.sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr),
	.sdc_byte_in_data(sdc_byte_in_data), .sdc_byte_out_data(sdc_byte_out_data));

// the I/O read data in a register (taken every clock: the CPU uses the one of the clock before its
// ce, ucf: the address is steady by then), so no path from a clk register into the CPU in one clock
wire [31:0] io_mux =
	(iowadr == 4'd0) ? cnt1 :
	(iowadr == 4'd1) ? { 20'd0, btn, swi } :
	(iowadr == 4'd2) ? { 24'd0, uart_rx_data } :
	(iowadr == 4'd3) ? { 30'd0, uart_tx_rdy, uart_rx_rdy } :
	(iowadr == 4'd4) ? spiRx :
	(iowadr == 4'd5) ? { 31'd0, spiRdy } :
	(iowadr == 4'd6) ? { 3'd0, rdyKbd, dataMs } :
	(iowadr == 4'd7) ? { 24'd0, dataKbd } :
	(iowadr == 4'd9) ? { 24'd0, gpoc } : 32'd0;
reg [31:0] io_q = 32'd0;
always @(posedge clk) io_q <= io_mux;
assign codebus = rom ? romout : ram_q;
assign inbus = ~ioenb ? ram_q : io_q;

endmodule
