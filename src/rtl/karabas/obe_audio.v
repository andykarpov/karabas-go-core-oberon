`timescale 1ns / 1ps
`default_nettype none
/*
 obe_audio.v
 The sound of the board (Oberon has none: the base set, docs/PLAN.md): the line in and the MIDI synth
 SAM2695 of the board through the PCM1808 ADC (slave mode: ADC_CLK = clk_a = 256 fs, fs 97.7 kHz from
 i2s_transceiver, as mm_audio of core-maximite / doom_audio of core-doom), x2 (the SAM2695 is quiet),
 saturated to 16 bits for the PCM5102, HDMI and the peaks.
*/
module obe_audio (
	input wire clk_a,                     // 25 MHz
	input wire reset,
	output wire adc_bck,
	output wire adc_lrck,
	input wire adc_dout,
	output reg signed [15:0] snd_l = 16'sd0,
	output reg signed [15:0] snd_r = 16'sd0
);

wire [23:0] adc_l24, adc_r24;
i2s_transceiver adc (
	.reset_n(~reset),
	.mclk(clk_a),
	.sclk(adc_bck),
	.ws(adc_lrck),
	.sd_tx(),
	.sd_rx(adc_dout),
	.l_data_tx(24'b0),
	.r_data_tx(24'b0),
	.l_data_rx(adc_l24),
	.r_data_rx(adc_r24)
);
// x2: the 16-bit sample in 18 bits, shifted
wire signed [17:0] mix_l = { adc_l24[23], adc_l24[23:8], 1'b0 };
wire signed [17:0] mix_r = { adc_r24[23], adc_r24[23:8], 1'b0 };
always @(posedge clk_a) begin
	snd_l <= (mix_l > 18'sd32767) ? 16'sh7FFF : (mix_l < -18'sd32768) ? 16'sh8000 : mix_l[15:0];
	snd_r <= (mix_r > 18'sd32767) ? 16'sh7FFF : (mix_r < -18'sd32768) ? 16'sh8000 : mix_r[15:0];
end

endmodule
