// Wrapper smoke test: plays rooms 0 to 2 through the board glue (debounce, serial
// controls, display scan), then checks reset and step mode.
// Run: iverilog -g2012 -o /tmp/top_tb top_tb.v top.v debounce.v rtl/*.v rtl/rooms/*.v && vvp /tmp/top_tb
`default_nettype none
`timescale 1ns / 1ps

module BUFG (input wire I, output wire O);  // simulation stand-in for the Xilinx primitive
  assign O = I;
endmodule

module top_tb;
  reg clk = 0;
  always #5 clk = ~clk;
  reg [15:8] sw = 0;
  reg [2:0] mode_sw = 0;
  reg btnC = 0, btnD = 0, btnR = 0, btnU = 0;
  reg key_sw = 0;
  reg bench_sw = 0;
  reg [7:0] ext_ui = 0; reg [2:0] ext_uio = 0; reg ext_clk = 0; reg ext_rst_n = 1;
  wire [4:0] ext_uio_o;
  reg dseen = 0, wseen = 0;
  always @(ext_uio_o) begin if (ext_uio_o[2]) dseen = 1; if (ext_uio_o[3]) wseen = 1; end
  reg [1:0] key_idx = 0;
  wire [6:0] seg; wire dp; wire [3:0] an; wire [15:0] led; wire [7:3] ja_out;

  top #(.CLK_HALF(2), .SLOW_HALF(8), .DEBOUNCE_CYCLES(40), .STRETCH_CYCLES(800),
        .SCAN_BIT(3), .TICK_BITS(9)) dut (
      .clk(clk), .sw(sw), .mode_sw(mode_sw), .key_sw(key_sw), .bench_sw(bench_sw), .ext_ui(ext_ui), .ext_uio(ext_uio), .ext_clk(ext_clk), .ext_rst_n(ext_rst_n), .ext_uio_o(ext_uio_o), .key_idx(key_idx), .btnC(btnC), .btnD(btnD), .btnR(btnR),
      .btnU(btnU), .ja_out(ja_out), .seg(seg), .dp(dp), .an(an), .led(led));

  // active-low segment patterns for digits 0..3 (~{g,f,e,d,c,b,a})
  function [6:0] digit_seg(input integer d);
    case (d)
      0: digit_seg = ~7'b0111111;
      1: digit_seg = ~7'b0000110;
      2: digit_seg = ~7'b1011011;
      4: digit_seg = ~7'b1100110;
      default: digit_seg = ~7'b1001111;
    endcase
  endfunction

  integer errors = 0;
  integer j;

  // the display is multiplexed: wait for the room digit's turn, then check it
  task expect_digit(input integer d, input dp_lit);
    integer n;
    begin
      n = 0;
      while (an !== 4'b1110 && n < 100) begin @(posedge clk); n = n + 1; end
      if (seg !== digit_seg(d) || dp !== ~dp_lit) begin
        $display("FAIL: expected digit %0d dp_lit=%0d, seg=%b dp=%b", d, dp_lit, seg, dp);
        errors = errors + 1;
      end else $display("ok: digit %0d shown, dp %s", d, dp_lit ? "lit" : "off");
    end
  endtask

  // a wrong code must light only segment g of the next digit while stretched
  task expect_wrong_flash(input integer want);
    integer n; reg seen;
    begin
      n = 0; seen = 0;
      while (n < 100) begin
        @(posedge clk); n = n + 1;
        if (an === 4'b1101 && seg === 7'b0111111) seen = 1;
      end
      if (seen !== want[0]) begin
        $display("FAIL: wrong-flash seen=%0d, expected %0d", seen, want);
        errors = errors + 1;
      end else $display("ok: wrong flash %s", want ? "shown on next digit (g)" : "absent");
    end
  endtask

  task press(input [7:0] code);          // switches, then the submit button
    begin sw = code; #200; btnC = 1; #1500; btnC = 0; #1000; end
  endtask

  task serial_bit(input b);              // data on SW0, one press of btnR = one clock edge
    begin mode_sw[0] = b; #200; btnR = 1; #1000; btnR = 0; #800; end
  endtask

  task send16(input [15:0] v);
    integer i;
    begin for (i = 15; i >= 0; i = i - 1) serial_bit(v[i]); mode_sw[0] = 0; end
  endtask

  // ---- TT mode: a microcontroller steps the design clock and drives the demo board pins ----
  task pcycle;                           // one full design clock: rise, fall
    begin ext_clk = 1; #100; ext_clk = 0; #100; end
  endtask
  task pcycles(input integer n);
    integer k;
    begin for (k = 0; k < n; k = k + 1) pcycle; end
  endtask
  task ppress(input [7:0] code);         // same shape as the cocotb press(): 4 cycles held, 4 idle
    begin ext_ui = code; ext_uio[0] = 1; pcycles(4); ext_uio[0] = 0; pcycles(4); end
  endtask

  // the answer key must equal the password the design derives from its own seed
  task check_key;
    integer i; reg [7:0] want;
    begin
      key_sw = 1;
      for (i = 0; i < 4; i = i + 1) begin
        key_idx = i; #100;
        want = (dut.dut.seed[15:8] ^ 8'h5C) + 8'h11 * i;
        if (led[7:0] !== want) begin
          $display("FAIL: key[%0d] = %h, expected %h (seed %h)", i, led[7:0], want, dut.dut.seed);
          errors = errors + 1;
        end else $display("ok: answer key byte %0d = %h", i, led[7:0]);
      end
      key_sw = 0; #100;
      if (led[7:0] !== sw[15:8]) begin $display("FAIL: LEDs do not mirror the switches with the key off"); errors = errors + 1; end
    end
  endtask

  initial begin
    #160000;                             // power-on reset, then the reset chase (6 ticks of 512 clocks)
    expect_digit(0, 0);
    expect_wrong_flash(0);
    press(8'h00);  expect_wrong_flash(1);  #250000;  expect_digit(0, 0);  // wrong code
    #8000; expect_wrong_flash(0);        // the flash has ended
    press(8'h3C);  #250000;  expect_digit(1, 1);                           // room 0 -> door, dp lit
    check_key;
    press(8'h11); press(8'h6E); press(8'hA4); press(8'hD9);
    #250000;  expect_digit(2, 1);                                          // room 1 -> door
    send16(16'hB3A5);                    // room 2: the frame over the serial controls
    press(8'h00);  #250000;  expect_digit(3, 1);
    btnD = 1; #1000; btnD = 0; #250000;    // reset button
    expect_digit(0, 0);
    // TT mode off (SW7 down): activity on every external pin must be ignored
    ext_ui = 8'hFF; ext_uio = 3'b111; ext_rst_n = 0; #1000; pcycles(4); #3000;
    ext_ui = 8'h3C; ext_uio[0] = 1; #800; ext_uio[0] = 0; #250000;
    ext_ui = 0; ext_uio = 0; ext_rst_n = 1;
    expect_digit(0, 0);
    // TT mode on: the microcontroller owns the clock, so the clock only moves when ext_clk toggles
    bench_sw = 1; #1000;
    ext_rst_n = 0; #1000; pcycles(6); ext_rst_n = 1; #1000; pcycles(4);   // reset needs clock edges
    begin : pico_hold
      reg c0; c0 = led[15];
      #5000;
      if (led[15] !== c0) begin $display("FAIL: TT mode clock moved without ext_clk"); errors = errors + 1; end
      else $display("ok: TT mode holds the clock between steps");
    end
    wseen = 0; ppress(8'h00);            // wrong code in room 0
    if (!wseen) begin $display("FAIL: wrong pulse not seen on ext_uio_o[3]"); errors = errors + 1; end
    else $display("ok: wrong pulse seen on JB9");
    dseen = 0; ppress(8'h3C);            // room 0 solved
    if (!dseen) begin $display("FAIL: door pulse not seen on ext_uio_o[2]"); errors = errors + 1; end
    else $display("ok: door pulse seen on JB8");
    ppress(8'h11); ppress(8'h6E); ppress(8'hA4); ppress(8'hD9);        // room 1
    begin : pico_room2                   // room 2: frame 0xB3A5, three cycles per phase like cocotb serial_bit
      integer q;
      for (q = 15; q >= 0; q = q - 1) begin
        ext_uio[1] = (16'hB3A5 >> q) & 1; pcycles(3); ext_uio[2] = 1; pcycles(3); ext_uio[2] = 0; pcycles(3);
      end
      ext_uio[1] = 0;
    end
    ppress(8'h00);                       // submit the frame: room 2 -> 3
    // room 3 race, the cocotb way: pass the check with 0x05, change to 0xF5 after 3 cycles
    dseen = 0; ext_ui = 8'h05; ext_uio[0] = 1; pcycles(3); ext_ui = 8'hF5; pcycles(4); ext_uio[0] = 0; pcycles(4);
    if (!dseen) begin $display("FAIL: room 3 race did not open the door at delay 3"); errors = errors + 1; end
    else $display("ok: room 3 race wins at delay 3 through the external pins");
    pcycles(3000);                       // let the door animation finish (TICK_BITS = 9 in this bench)
    expect_digit(4, 1);
    ext_ui = 0; bench_sw = 0; #1000;
    // step mode: the design clock follows btnU and nothing else
    mode_sw[1] = 1; #1000;
    if (led[15] !== 1'b0) begin $display("FAIL: step mode clock not low"); errors = errors + 1; end
    #3000;
    if (led[15] !== 1'b0) begin $display("FAIL: step mode clock moved on its own"); errors = errors + 1; end
    btnU = 1; #1500;
    if (led[15] !== 1'b1) begin $display("FAIL: btnU did not raise the clock"); errors = errors + 1; end
    btnU = 0; #1500;
    if (led[15] !== 1'b0) begin $display("FAIL: btnU release did not lower the clock"); errors = errors + 1; end
    else $display("ok: step mode follows btnU");
    if (errors == 0) $display("WRAPPER PASS"); else $display("WRAPPER FAIL");
    $finish;
  end
endmodule
