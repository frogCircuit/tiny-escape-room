/*
 * Room 8, Archive. Hardware idea: a CRC is linear, so tags can be forged. Four submits
 * push a 4-byte message into the shared register; the register is then shifted out
 * MSB first through a CRC-8 (poly 0x07, init 0x5B, no final XOR), one bit per cycle.
 * For a message that does not start with 0xAD the tag can be clocked out on uio[4].
 * For a message that starts with 0xAD there is no tag; a fifth submit supplies one,
 * and the shared comparator checks it. A valid tag opens the door.
 */
`default_nettype none

module room8 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       submit,
    input  wire       en,
    input  wire       strobe,      // serial clock: shifts the tag out
    input  wire       match,       // shift_q[7:0] == crc, from the shared comparator
    input  wire [7:0] msg_hi,      // shift_q[31:24]: first byte, then the bit being fed in
    output wire       load_byte,   // push ui_in into the shared register
    output wire       shift,       // shift the shared register (zeros in) while computing
    output reg  [7:0] crc,
    output wire       door_open,
    output wire       wrong,
    output wire       ser_out
);
  localparam [1:0] ENTER = 2'd0, COMPUTE = 2'd1, TAG = 2'd2, WAITTAG = 2'd3;
  localparam [7:0] POLY = 8'h07;
  localparam [7:0] INIT = 8'h5B;

  reg [1:0] state;
  reg [1:0] cnt;      // message bytes entered so far
  reg [4:0] ccnt;     // CRC bit counter
  reg       is_ad;    // the message starts with 0xAD
  reg       chk;      // the tag byte is in the register: compare this cycle

  wire act = submit & en & (state != COMPUTE);   // submits are ignored while computing
  wire fb  = crc[7] ^ msg_hi[7];                  // MSB-first CRC feedback

  assign load_byte = act;
  assign shift     = en & (state == COMPUTE);
  assign door_open = en & chk & match;
  assign wrong     = en & chk & ~match;
  assign ser_out   = en & (state == TAG) & crc[7];

  always @(posedge clk) begin
    if (!rst_n) begin
      state <= ENTER;
      cnt   <= 2'd0;
      ccnt  <= 5'd0;
      is_ad <= 1'b0;
      chk   <= 1'b0;
      crc   <= 8'h00;
    end else begin
      chk <= 1'b0;
      case (state)
        ENTER: if (act) begin
          if (cnt == 2'd3) begin              // fourth byte in: compute the CRC
            cnt   <= 2'd0;
            ccnt  <= 5'd0;
            crc   <= INIT;
            state <= COMPUTE;
          end else cnt <= cnt + 2'd1;
        end
        COMPUTE: begin
          if (ccnt == 5'd0) is_ad <= (msg_hi == 8'hAD);
          crc  <= {crc[6:0], 1'b0} ^ (fb ? POLY : 8'h00);
          ccnt <= ccnt + 5'd1;
          if (ccnt == 5'd31) state <= is_ad ? WAITTAG : TAG;
        end
        TAG: begin
          if (act) begin                      // a new message starts; this was its first byte
            cnt   <= 2'd1;
            state <= ENTER;
          end else if (strobe & en) begin
            crc <= {crc[6:0], 1'b0};          // next tag bit to the output
          end
        end
        WAITTAG: if (act) begin               // the tag byte goes into the register now
          chk   <= 1'b1;
          cnt   <= 2'd0;
          state <= ENTER;
        end
      endcase
    end
  end
endmodule
