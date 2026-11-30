/*
 * Room 9, Exit. Hardware idea: the exit asks for the whole seed. Two submits load the two
 * bytes of the guess into the shared shift register (high byte first); the shared comparator
 * checks the low 16 bits of that register against the seed register. A match sets `won`:
 * the display shows F and a small ROM, the flag followed by a run code made from the seed,
 * is clocked out on the serial output pin, one bit per serial clock (sample, then clock).
 * The player gets the seed bytes from the leaks in rooms 4 (high byte) and 6 (low byte).
 */
`default_nettype none

module room9 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        submit,
    input  wire        en,
    input  wire        strobe,      // one cycle per serial clock rising edge
    input  wire        match,       // shift_q[15:0] == seed, from the shared comparator
    input  wire [15:0] seed,
    output wire        load_byte,   // push ui_in into the shared register
    output wire        door_open,
    output wire        wrong,
    output wire        ser_out,
    output reg         won          // the flag is open: the display shows F
);
  // flag: ASCII "COCO-CAFE", then the run code: the seed xor a public constant
  localparam [15:0] RUN_K = 16'hA53C;
  localparam [6:0]  LAST  = 7'd88;          // 11 bytes of 8 bits

  reg       second;                         // 0: next submit is the high byte, 1: the low byte
  reg       chk;                            // both bytes are in the register: compare this cycle
  reg [6:0] bitcnt;                         // which ROM bit is on the serial pin

  wire act = submit & en & ~won & ~chk;
  assign load_byte = act;
  assign door_open = en & chk & match;
  assign wrong     = en & chk & ~match;

  reg [7:0] rom_byte;
  always @* begin
    case (bitcnt[6:3])
      4'd0:    rom_byte = "C";
      4'd1:    rom_byte = "O";
      4'd2:    rom_byte = "C";
      4'd3:    rom_byte = "O";
      4'd4:    rom_byte = "-";
      4'd5:    rom_byte = "C";
      4'd6:    rom_byte = "A";
      4'd7:    rom_byte = "F";
      4'd8:    rom_byte = "E";
      4'd9:    rom_byte = seed[15:8] ^ RUN_K[15:8];
      default: rom_byte = seed[7:0] ^ RUN_K[7:0];
    endcase
  end
  assign ser_out = won & (bitcnt != LAST) & rom_byte[3'd7 - bitcnt[2:0]];

  always @(posedge clk) begin
    if (!rst_n) begin
      second <= 1'b0;
      chk    <= 1'b0;
      won    <= 1'b0;
      bitcnt <= 7'd0;
    end else begin
      chk <= 1'b0;
      if (act) begin
        second <= ~second;
        chk    <= second;                   // the low byte just went in
      end
      if (chk & match & en) won <= 1'b1;
      if (won & en & strobe & (bitcnt != LAST)) bitcnt <= bitcnt + 7'd1;
    end
  end
endmodule
