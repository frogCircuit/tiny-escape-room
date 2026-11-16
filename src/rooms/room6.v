/*
 * Room 6, Radio room. Hardware idea: a stream cipher made from a 16-bit Galois LFSR
 * (shift right; when the bit falling out is 1, XOR the tap mask into the register).
 * Each serial clock steps it once: the bit falling out is the keystream bit, and the
 * sent bit XOR that keystream bit comes back on uio[4]. After a submit, the next 16
 * sent bits are compared with the keystream instead (output muted, no early exit);
 * all 16 right opens the door. The LFSR is loaded from the seed's low byte when the
 * room opens, so recovering its state gives seed_lo for room 9.
 */
`default_nettype none

module room6 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       submit,
    input  wire       en,
    input  wire       load,       // one cycle when the room opens: load the LFSR from the seed
    input  wire       strobe,     // one cycle per serial clock rising edge
    input  wire       bit_in,     // the serial data bit for that strobe
    input  wire [7:0] seed_lo,
    output wire       door_open,
    output wire       wrong,
    output wire       ser_out
);
  localparam [7:0]  C2   = 8'h96;     // nonzero, so the loaded state is never all zeros
  localparam [15:0] MASK = 16'hB400;  // x^16 + x^14 + x^13 + x^11 + 1, Galois form

  reg [15:0] lfsr;
  reg        answer;      // 1: comparing guesses, 0: encrypting
  reg [3:0]  acnt;        // answer bits so far
  reg        ok;          // every answer bit so far was right
  reg        out_q;       // last ciphertext bit

  wire ks   = lfsr[0];                                  // keystream bit = the bit falling out
  wire step = strobe & en;
  wire [15:0] next = {1'b0, lfsr[15:1]} ^ (ks ? MASK : 16'h0000);

  wire last_bit  = step & answer & (acnt == 4'd15);
  wire all_right = ok & (bit_in == ks);
  assign door_open = last_bit & all_right;
  assign wrong     = last_bit & ~all_right;
  assign ser_out   = en & out_q;

  always @(posedge clk) begin
    if (!rst_n) begin
      lfsr   <= 16'h0000;
      answer <= 1'b0;
      acnt   <= 4'd0;
      ok     <= 1'b1;
      out_q  <= 1'b0;
    end else if (load) begin
      lfsr   <= {seed_lo ^ C2, seed_lo};
      answer <= 1'b0;
      acnt   <= 4'd0;
      ok     <= 1'b1;
      out_q  <= 1'b0;
    end else begin
      if (step) begin
        lfsr <= next;                                   // every serial clock steps once
        if (answer) begin
          out_q <= 1'b0;                                // muted while answering
          if (bit_in != ks) ok <= 1'b0;
          acnt <= acnt + 4'd1;
          if (acnt == 4'd15) answer <= 1'b0;            // 16 bits judged: back to encrypting
        end else begin
          out_q <= bit_in ^ ks;
        end
      end
      if (submit & en) begin                            // start (or restart) an answer
        answer <= 1'b1;
        acnt   <= 4'd0;
        ok     <= 1'b1;
        out_q  <= 1'b0;
      end
    end
  end
endmodule
