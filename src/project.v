/*
 * Copyright (c) 2026 Fernando Valdez
 * SPDX-License-Identifier: Apache-2.0
 *
 * Tiny Escape Room, top level. Hardware idea: a room counter gates ten small
 * puzzles; they share one comparator and one shift register, and the display
 * shows which room is open. Rooms 0 to 9.
 */

`default_nettype none

module tt_um_tiny_escape_room #(
    parameter TICK_BITS = 16        // animation step = 2^TICK_BITS clocks (the testbench shortens it)
) (
    input  wire [7:0] ui_in,    // Dedicated inputs: 8-bit DIP code and data
    output wire [7:0] uo_out,   // Dedicated outputs: seven-segment a..g, dp
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  // ---- pin plan (CLAUDE.md section 3) ----
  // uio[0] submit, uio[1] serial in, uio[2] serial clk (inputs)
  // uio[3] busy, [4] serial out, [5] buzzer, [6] door pulse, [7] wrong pulse (outputs)
  assign uio_oe = 8'b1111_1000;

  // ---- submit button -> one-cycle pulse ----
  wire submit;
  submit_edge u_submit (.clk(clk), .rst_n(rst_n), .btn(uio_in[0]), .pulse(submit));

  // ---- free-running counter and seed register ----
  wire [15:0] free_cnt;
  free_counter u_free (.clk(clk), .rst_n(rst_n), .count(free_cnt));

  reg [15:0] seed;  // written once per run, on the room 0 door_open edge

  // ---- room controller ----
  wire [3:0] room;
  wire [9:0] en;
  wire       door0, door1, door2, door3, door4, door5, door6, door7, door8, door9;
  wire       wrong0, wrong1, wrong2, wrong3, wrong4, wrong5, wrong6, wrong7, wrong8, wrong9;
  wire       door_open = door0 | door1 | door2 | door3 | door4 | door5 | door6 | door7 | door8 | door9;
  wire       wrong     = wrong0 | wrong1 | wrong2 | wrong3 | wrong4 | wrong5 | wrong6 | wrong7 | wrong8 | wrong9;
  room_ctrl u_room_ctrl (.clk(clk), .rst_n(rst_n), .door_open(door_open), .room(room), .en(en));

  always @(posedge clk) begin
    if (!rst_n) seed <= 16'd0;
    else if (door0) seed <= free_cnt;
  end

  // ---- serial input: strobe + data bit (shifted into the shared register in rooms 2 and 5) ----
  wire serial_strobe, serial_bit;
  serial_in u_serial (
      .clk(clk), .rst_n(rst_n), .sclk(uio_in[2]), .sdata(uio_in[1]),
      .strobe(serial_strobe), .bit_in(serial_bit)
  );

  // ---- constants, shared comparator and shift register ----
  wire [2:0]  r1_state;
  wire [1:0]  r4_idx, r5_state;
  wire [7:0]  r8_crc;
  wire [15:0] expected;
  wire [7:0]  s1;
  consts u_consts (
      .room(room), .r1_state(r1_state), .r4_idx(r4_idx), .seed(seed),
      .r5_state(r5_state), .r8_crc(r8_crc), .expected(expected), .s1(s1)
  );

  wire        match, r4_load, r8_load, r8_shift, r9_load, r7_load, r7_use_mix, r7_lock;
  wire [7:0]  r7_byte;
  wire        wrap = &free_cnt;       // one pulse per 65,536 clocks (room 7's lockout clock)
  wire [7:0]  r4_byte;
  wire [31:0] shift_q;
  // what the comparator looks at depends on the room
  wire [15:0] cmp_a = (en[2] | en[7] | en[9]) ? shift_q[15:0] :
                      en[4] ? {8'h00, r4_byte} :
                      (en[5] | en[8]) ? {8'h00, shift_q[7:0]} : {8'h00, ui_in};
  shared_regs u_shared (
      .clk(clk), .rst_n(rst_n),
      .shift_en((serial_strobe & (en[2] | en[5])) | r8_shift), .shift_in(serial_bit & ~r8_shift),
      .load_byte(r4_load | r8_load | r9_load | r7_load), .byte_in(r7_use_mix ? r7_byte : ui_in),
      .shift_q(shift_q),
      .cmp_a(cmp_a), .cmp_b(expected), .match(match)
  );

  // ---- rooms ----
  wire r4_busy, r5_ser_out, r6_ser_out, r8_ser_out, r9_ser_out, won;
  room0 u_room0 (.submit(submit), .en(en[0]), .match(match), .door_open(door0), .wrong(wrong0));
  room1 u_room1 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[1]), .match(match),
      .code(ui_in), .s1(s1), .door_open(door1), .wrong(wrong1), .state(r1_state)
  );
  room2 u_room2 (.submit(submit), .en(en[2]), .match(match), .door_open(door2), .wrong(wrong2));
  room3 u_room3 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[3]), .ui_hi(ui_in[7:4]),
      .door_open(door3), .wrong(wrong3)
  );
  room4 u_room4 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[4]), .shift_q(shift_q),
      .match(match), .load_byte(r4_load), .cur_byte(r4_byte), .idx(r4_idx),
      .busy(r4_busy), .door_open(door4), .wrong(wrong4)
  );
  room5 u_room5 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[5]), .strobe(serial_strobe),
      .match(match), .room(room), .state(r5_state), .door_open(door5), .wrong(wrong5),
      .ser_out(r5_ser_out)
  );
  room6 u_room6 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[6]), .load(door5),
      .strobe(serial_strobe), .bit_in(serial_bit), .seed_lo(seed[7:0]),
      .door_open(door6), .wrong(wrong6), .ser_out(r6_ser_out)
  );
  room7 u_room7 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[7]), .match(match), .top24(shift_q[31:8]),
      .wrap(wrap), .load_byte(r7_load), .use_mix(r7_use_mix), .mix_byte(r7_byte),
      .door_open(door7), .wrong(wrong7), .lockout(r7_lock)
  );
  room8 u_room8 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[8]), .strobe(serial_strobe),
      .match(match), .msg_hi(shift_q[31:24]), .load_byte(r8_load), .shift(r8_shift),
      .crc(r8_crc), .door_open(door8), .wrong(wrong8), .ser_out(r8_ser_out)
  );
  room9 u_room9 (
      .clk(clk), .rst_n(rst_n), .submit(submit), .en(en[9]), .strobe(serial_strobe),
      .match(match), .seed(seed), .load_byte(r9_load), .door_open(door9), .wrong(wrong9),
      .ser_out(r9_ser_out), .won(won)
  );

  // ---- display: room digit, with the animations on top ----
  wire [7:0] room_seg;
  display u_display (.digit(won ? 4'hF : room), .dp(1'b0), .seg_out(room_seg));

  // ---- registered one-cycle pulses for the optional companion board ----
  reg door_q, wrong_q;
  always @(posedge clk) begin
    if (!rst_n) begin
      door_q  <= 1'b0;
      wrong_q <= 1'b0;
    end else begin
      door_q  <= door_open;
      wrong_q <= wrong;
    end
  end

  wire buzzer;
  anim #(.TICK_BITS(TICK_BITS)) u_anim (
      .clk(clk), .rst_n(rst_n), .free_cnt(free_cnt), .submit(submit),
      .door(door_q), .wrong(wrong_q), .lockout(r7_lock), .idle_seg(room_seg[6:0]),
      .seg_out(uo_out), .buzzer(buzzer)
  );

  assign uio_out = {wrong_q, door_q, buzzer, r5_ser_out | r6_ser_out | r8_ser_out | r9_ser_out, r4_busy, 3'b000};

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, uio_in[7:3], room_seg[7], 1'b0};

endmodule
