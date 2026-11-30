/*
 * Pico wiring test (board only, not part of the design). Loads in place of the game and checks
 * every wire between the Pico and the Basys 3.
 *
 * The 13 signals the Pico drives are encoded onto the 5 wires the FPGA drives back: signal i,
 * when high, puts its 5-bit CODE(i) on the outputs (several high at once are ORed). solver/
 * pico_wiretest.py raises one signal at a time and checks the code it reads. The first five
 * signals get one-hot codes, so those also prove each of the five output wires by itself.
 *
 * Signals 13 to 18 (codes 13 to 18) are the spare JXADC pins XA2_P, XA3_P, XA4_P, XA1_N, XA2_N, XA3_N,
 * pulled up and active low like rst_n, so a rst_n wire plugged into the wrong header pin is found.
 *
 *   i : signal              CODE        i : signal              CODE
 *   0 : ui_in[0]  JC1       00001       7 : ui_in[7]  JC10      00110
 *   1 : ui_in[1]  JC2       00010       8 : uio[0] submit JB1   00111
 *   2 : ui_in[2]  JC3       00100       9 : uio[1] sdata  JB2   01001
 *   3 : ui_in[3]  JC4       01000      10 : uio[2] sclk   JB3   01010
 *   4 : ui_in[4]  JC7       10000      11 : clk           JB10  01011
 *   5 : ui_in[5]  JC8       00011      12 : rst_n (low = active) XA4_N  01100
 *   6 : ui_in[6]  JC9       00101
 * Output bit -> pin: 0 busy JB4, 1 serial out JB7, 2 door JB8, 3 wrong JB9, 4 buzzer XA1_P.
 * LED0..LED12 show the 13 signals live (rst_n shown inverted: lit = low).
 *
 * WALK MODE (SW15 up): the five outputs are driven by the FPGA alone, ignoring all inputs, so
 * the output wires can be checked without trusting the input wires. A 1.34 s cycle of eight
 * 168 ms phases: phase 0 all five high (sync marker), phases 1 to 5 output bit 0 to 4 alone
 * high, phases 6 and 7 all low. solver/pico_wiretest.py maps each output wire to its Pico pin.
 */
`default_nettype none

module main (
    input  wire        clk,         // 100 MHz board clock, for walk mode
    input  wire        walk,        // SW15
    input  wire [7:0]  ext_ui,
    input  wire [2:0]  ext_uio,
    input  wire        ext_clk,
    input  wire        ext_rst_n,   // XA4_N
    input  wire [5:0]  ext_xa,      // spare JXADC pins XA2_P XA3_P XA4_P XA1_N XA2_N XA3_N, pulled up, to find a misplaced rst_n
    output wire [4:0]  ext_uio_o,
    output wire [15:0] led
);
  wire [18:0] s = {~ext_xa, ~ext_rst_n, ext_clk, ext_uio, ext_ui};

  // CODE(i) is C[5*i +: 5]; signal 0 is at the right
  localparam [94:0] C = {5'd18, 5'd17, 5'd16, 5'd15, 5'd14, 5'd13,
                         5'b01100, 5'b01011, 5'b01010, 5'b01001, 5'b00111, 5'b00110, 5'b00101,
                         5'b00011, 5'b10000, 5'b01000, 5'b00100, 5'b00010, 5'b00001};

  // output bit k is high when any signal whose code has bit k set is high
  wire [4:0] code_out;
  genvar k, g;
  generate
    for (k = 0; k < 5; k = k + 1) begin : outbit
      wire [18:0] mask;
      for (g = 0; g < 19; g = g + 1) begin : sel
        assign mask[g] = C[5*g + k];
      end
      assign code_out[k] = |(s & mask);
    end
  endgenerate

  // walk mode
  reg [26:0] cnt = 27'd0;
  always @(posedge clk) cnt <= cnt + 27'd1;
  wire [2:0] ph = cnt[26:24];                       // 2^24 clocks = 167.8 ms per phase
  wire [4:0] walkout = (ph == 3'd0) ? 5'b11111 :
                       (ph <= 3'd5) ? (5'b00001 << (ph - 3'd1)) : 5'b00000;

  assign ext_uio_o = walk ? walkout : code_out;
  assign led = s[15:0];
endmodule
