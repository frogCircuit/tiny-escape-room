/*
 * Basys 3 board wrapper for tt_um_tiny_escape_room. NOT part of the Tiny Tapeout
 * submission; all board glue lives here.
 *
 *   sw[15:8]     -> ui_in[7:0]  (SW8 = bit 0 ... SW15 = bit 7; SW4 is dead on the author's board)
 *   btnC         -> uio[0] submit (debounced)
 *   btnR         -> uio[2] serial clock (debounced; one press = one rising edge)
 *   SW0          -> uio[1] serial data
 *   SW1          -> step mode: the design clock follows btnU (press = high, release = low)
 *   SW2          -> slow mode: about 10 Hz, so a human can time room 4's busy pin
 *   btnU         -> manual clock in step mode (room 3 needs single-stepping)
 *   btnD         -> reset (hold it; in step mode also step the clock so the reset is seen)
 *   JA4, JA7..JA10 -> uio[3..7] outputs: JA4 busy, JA7 serial out, JA8 BUZZER, JA9 door, JA10 wrong.
 *                 The Pmod names skip GND/3V3 (JA5, JA6, JA11, JA12), so JA8 is the 6th SIGNAL pin
 *                 along the header, not the 8th; the 8th signal pin is JA10 (verified on the board).
 *   right digit  -> uo_out (the display is active-low and multiplexed, so segments are
 *                   inverted and the digits are scanned); the next digit to the left lights
 *                   segment g during a wrong-code flash
 *   led[7:0]     -> mirror SW8..SW15, or the room 4 ANSWER KEY while SW3 is up (see below)
 *   led[12:8]    -> uio_out[4:0] (LED11 = busy, LED12 = serial out)
 *   led[13]      -> buzzer activity, stretched (lit for ~0.2 s after the buzzer pin last went high)
 *   led[14]      -> door pulse, stretched
 *   led[15]      -> the design clock (see it move in step and slow mode)
 *
 * ANSWER KEY (wrapper-only test aid, off by default, not part of the design): the wrapper keeps
 * a copy of the design's free counter, captures the seed when the first door opens, and with
 * SW3 up shows password byte P[i] on LED0..LED7 (LED0 = bit 0). i is set by SW6 (bit 1) and
 * SW5 (bit 0). P[i] = (seed_hi ^ 0x5C) + i * 0x11. Solving room 4 by timing instead stays
 * possible: watch LED11 in slow mode.
 *
 * TT MODE (SW7 up): a microcontroller plays the part of the Tiny Tapeout demo board's RP2040.
 * The design sees exactly the pins it has on the demo board: ui_in, uio_in, clk, rst_n in;
 * uio_out and uo_out out. Every Pmod pin below is a plain wire to one Pico GPIO, so a script
 * written against these names runs unchanged on the board with real silicon (only the name to
 * GPIO table differs). With SW7 down all of these inputs are ignored, so a floating pin cannot
 * fire a phantom submit; the board switches and buttons work as before.
 *   JC1,JC2,JC3,JC4,JC7,JC8,JC9,JC10  (ext_ui)       ui_in[0..7]       Pico -> FPGA
 *   JB1  (ext_uio[0])  uio[0] submit    ORed with btnC                 Pico -> FPGA
 *   JB2  (ext_uio[1])  uio[1] serial data, ORed with SW0               Pico -> FPGA
 *   JB3  (ext_uio[2])  uio[2] serial clock, ORed with btnR             Pico -> FPGA
 *   JB4  (ext_uio_o[0]) uio[3] busy                                    FPGA -> Pico
 *   JB7  (ext_uio_o[1]) uio[4] serial out                              FPGA -> Pico
 *   JB8  (ext_uio_o[2]) uio[6] door pulse                              FPGA -> Pico
 *   JB9  (ext_uio_o[3]) uio[7] wrong-code pulse                        FPGA -> Pico
 *   JB10 (ext_clk)     clk: the design clock while SW7 is up           Pico -> FPGA
 *   XA1_P (ext_uio_o[4]) uio[5] buzzer                                 FPGA -> Pico
 *   XA4_N (ext_rst_n)  rst_n, active low, pulled up                    Pico -> FPGA
 * Not wired: uo_out (the seven-segment display stays on the board only). The buzzer is also
 * still on JA8.
 * With SW7 up the Pico owns the design clock (SW1 is not needed) and every design input is
 * synchronous to it, so a script can place a pin change between two exact clock edges (room 3)
 * and count busy cycles (room 4). Door and wrong are one-cycle pulses; the Pico sees them
 * because it samples after every clock it generates.
 *
 * The 100 MHz board clock is divided to the demo-board rate (CLK_HALF sets the half
 * period in board cycles: 50 -> 1 MHz).
 */
`default_nettype none

module top #(
    parameter CLK_HALF        = 50,          // 100 MHz / (2*50) = 1 MHz
    parameter SLOW_HALF       = 5_000_000,   // 100 MHz / (2*5M) = 10 Hz
    parameter DEBOUNCE_CYCLES = 2_000_000,   // 20 ms at 100 MHz
    parameter STRETCH_CYCLES  = 20_000_000,  // 0.2 s at 100 MHz
    parameter SCAN_BIT        = 15,          // display scan rate: 100 MHz / 2^(SCAN_BIT+1) per digit
    parameter TICK_BITS       = 16           // animation step = 2^TICK_BITS design clocks
) (
    input  wire        clk,
    input  wire [15:8] sw,
    input  wire [2:0]  mode_sw,   // SW0 data, SW1 step mode, SW2 slow mode
    input  wire        key_sw,    // SW3: show the room 4 answer key on the LEDs
    input  wire        bench_sw,  // SW7: TT mode, a microcontroller drives the design
    input  wire [7:0]  ext_ui,    // JC: ui_in[7:0]
    input  wire [2:0]  ext_uio,   // JB1..JB3: uio[2:0] (submit, serial data, serial clock)
    input  wire        ext_clk,   // JB10: clk
    input  wire        ext_rst_n, // XA4_N: rst_n
    output wire [4:0]  ext_uio_o, // JB4 busy, JB7 serial out, JB8 door, JB9 wrong, XA1_P buzzer
    input  wire [1:0]  key_idx,   // SW6, SW5: which password byte
    input  wire        btnC,
    input  wire        btnD,
    input  wire        btnR,
    input  wire        btnU,
    output wire [7:3]  ja_out,    // JA4, JA7, JA8, JA9, JA10
    output reg  [6:0]  seg,
    output reg         dp,
    output reg  [3:0]  an,
    output wire [15:0] led
);

  // ---- TT mode inputs: two-flop synchronised to the board clock, gated by SW7 ----
  reg [7:0] ui_s1 = 8'd0, ui_s2 = 8'd0;
  reg [2:0] uio_s1 = 3'd0, uio_s2 = 3'd0;
  reg [1:0] eclk_s = 2'b00, bench_sync = 2'b00, erst_s = 2'b11;
  always @(posedge clk) begin
    ui_s1      <= ext_ui;
    ui_s2      <= ui_s1;
    uio_s1     <= ext_uio;
    uio_s2     <= uio_s1;
    eclk_s     <= {eclk_s[0], ext_clk};
    erst_s     <= {erst_s[0], ext_rst_n};
    bench_sync <= {bench_sync[0], bench_sw};
  end
  wire bench    = bench_sync[1];
  wire b_submit = bench & uio_s2[0];
  wire b_sdata  = bench & uio_s2[1];
  wire b_sclk   = bench & uio_s2[2];
  wire b_rst    = bench & ~erst_s[1];      // rst_n is active low

  // ---- power-on reset plus reset button, synchronised to the board clock ----
  reg [7:0] por = 8'd0;
  reg [1:0] rst_sync = 2'b00;
  always @(posedge clk) begin
    if (por != 8'hFF) por <= por + 8'd1;
    rst_sync <= {rst_sync[0], btnD | b_rst};
  end
  wire rst_n = (por == 8'hFF) & ~rst_sync[1];

  wire [7:0] ui_byte = bench ? ui_s2 : sw[15:8];

  // ---- debounced buttons (wrapper only) ----
  wire submit_db, sclk_db, step_db;
  debounce #(.CYCLES(DEBOUNCE_CYCLES)) u_db_submit (.clk(clk), .in(btnC), .out(submit_db));
  debounce #(.CYCLES(DEBOUNCE_CYCLES)) u_db_sclk   (.clk(clk), .in(btnR), .out(sclk_db));
  debounce #(.CYCLES(DEBOUNCE_CYCLES)) u_db_step   (.clk(clk), .in(btnU), .out(step_db));

  // ---- mode switches, synchronised ----
  reg [1:0] step_sync = 2'b00, slow_sync = 2'b00;
  always @(posedge clk) begin
    step_sync <= {step_sync[0], mode_sw[1] | bench};
    slow_sync <= {slow_sync[0], mode_sw[2]};
  end
  wire step_mode = step_sync[1];
  wire slow_mode = slow_sync[1];

  // ---- design clock: divided board clock, slow, or stepped by btnU ----
  localparam DIV_W = $clog2(SLOW_HALF);
  reg [DIV_W-1:0] div = 0;
  reg tt_clk_raw = 1'b0;
  wire [DIV_W-1:0] half = slow_mode ? SLOW_HALF - 1 : CLK_HALF - 1;
  always @(posedge clk) begin
    if (step_mode) begin
      div        <= 0;
      tt_clk_raw <= step_db | (bench & eclk_s[1]);
    end else if (div >= half) begin
      div        <= 0;
      tt_clk_raw <= ~tt_clk_raw;
    end else begin
      div <= div + 1'b1;
    end
  end
  wire tt_clk;
  BUFG u_bufg (.I(tt_clk_raw), .O(tt_clk));

  // ---- the design under test ----
  wire [7:0] uo_out, uio_out, uio_oe;
  tt_um_tiny_escape_room #(.TICK_BITS(TICK_BITS)) dut (
      .ui_in  (ui_byte),
      .uo_out (uo_out),
      .uio_in ({5'b00000, sclk_db | b_sclk, mode_sw[0] | b_sdata, submit_db | b_submit}),
      .uio_out(uio_out),
      .uio_oe (uio_oe),
      .ena    (1'b1),
      .clk    (tt_clk),
      .rst_n  (rst_n)
  );

  assign ja_out = uio_out[7:3];
  assign ext_uio_o = {uio_out[5], uio_out[7], uio_out[6], uio_out[4], uio_out[3]};

  // ---- LEDs: stretch the one-microsecond door pulse so it can be seen ----
  reg [$clog2(STRETCH_CYCLES+1)-1:0] door_cnt = 0, wrong_cnt = 0, buzz_cnt = 0;
  always @(posedge clk) begin
    if (uio_out[6]) door_cnt <= STRETCH_CYCLES;
    else if (door_cnt != 0) door_cnt <= door_cnt - 1'b1;
    if (uio_out[7]) wrong_cnt <= STRETCH_CYCLES;
    else if (wrong_cnt != 0) wrong_cnt <= wrong_cnt - 1'b1;
    if (uio_out[5]) buzz_cnt <= STRETCH_CYCLES;
    else if (buzz_cnt != 0) buzz_cnt <= buzz_cnt - 1'b1;
  end

  // ---- room 4 answer key (wrapper only) ----
  // rcnt is a copy of the design's free counter (same clock, same reset). The design latches
  // seed <= counter on the edge where door0 is high; door_q (uio_out[6]) is high one cycle
  // later, when rcnt has moved on by one, so the seed is rcnt - 1.
  reg [15:0] rcnt = 16'd0;
  reg        seen_door = 1'b0;
  reg [7:0]  seed_hi_cap = 8'd0;
  wire [15:0] rcnt_m1 = rcnt - 16'd1;
  always @(posedge tt_clk) begin
    if (!rst_n) begin
      rcnt        <= 16'd0;
      seen_door   <= 1'b0;
      seed_hi_cap <= 8'd0;
    end else begin
      rcnt <= rcnt + 16'd1;
      if (uio_out[6] && !seen_door) begin
        seen_door   <= 1'b1;
        seed_hi_cap <= rcnt_m1[15:8];
      end
    end
  end
  wire [7:0] key = (seed_hi_cap ^ 8'h5C) + {2'b00, key_idx, 2'b00, key_idx};

  assign led = {tt_clk_raw, door_cnt != 0, buzz_cnt != 0, uio_out[4:0],
                (key_sw & seen_door) ? key : ui_byte};

  // ---- display, time-multiplexed (active-low segments and anodes) ----
  // Right digit: the room number. Next digit to the left: only segment g, lit
  // while a wrong-code flash is stretched (red segments, easy to tell from the
  // green LEDs).
  wire wrong_on = (wrong_cnt != 0);
  reg [SCAN_BIT:0] scan = 0;
  always @(posedge clk) begin
    scan <= scan + 1'b1;
    if (!scan[SCAN_BIT]) begin
      seg <= ~uo_out[6:0];
      dp  <= ~uo_out[7];
      an  <= 4'b1110;
    end else begin
      seg <= ~7'b1000000;                    // g only
      dp  <= 1'b1;
      an  <= wrong_on ? 4'b1101 : 4'b1111;   // blank unless flashing
    end
  end

  wire _unused = &{uio_oe, 1'b0};
endmodule
