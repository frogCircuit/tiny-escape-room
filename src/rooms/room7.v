/*
 * Room 7, Server closet. Hardware idea: a small mixer the player has to invert with a solver.
 * Four submits load a 32-bit input into the shared shift register (first byte first). Then one
 * 8-bit adder works through it one byte per cycle, using the register's byte-load path, which
 * rotates the register by one byte each time. Each of 16 steps takes the top byte t and the next
 * byte u and pushes a new low byte:
 *     new = (rotl(t, ROT_T) + u) ^ RC ^ pass          (pass = step / 4, so 4 passes of 4 bytes)
 * Two more steps fold the result in the same datapath: they push (top ^ third byte) twice, so
 * the low 16 bits of the register become (x16 ^ x18, x17 ^ x19), which the shared comparator
 * checks against the constant T7 (consts.v) the way it checks room 2's frame. The fold throws
 * 16 bits away, so many inputs work; a solver finds one. A miss starts a lockout that ignores all input until the free
 * counter has wrapped twice (65,537 to 131,072 clocks; only segment g lit, a drone on the buzzer).
 * ROT_T and RC are read by solver/room7.py, which models the same 16 steps.
 */
`default_nettype none

module room7 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        submit,
    input  wire        en,
    input  wire        match,      // shift_q[15:0] == T7, from the shared comparator
    input  wire [23:0] top24,      // shift_q[31:8]: the top byte, the next one and the third
    input  wire        wrap,       // the free counter is at its last value (one pulse per 65,536 clocks)
    output wire        load_byte,  // push a byte into the shared register
    output wire        use_mix,    // that byte is the mixer's, not ui_in
    output wire [7:0]  mix_byte,
    output wire        door_open,
    output wire        wrong,
    output wire        lockout
);
  localparam [2:0] ROT_T = 3'd3;    // rotate the top byte left by this much before adding
  localparam [7:0] RC    = 8'h5B;   // round constant; the pass number is xored into its low bits

  localparam [1:0] ENTER = 2'd0, MIX = 2'd1, CHK = 2'd2, LOCK = 2'd3;

  reg [1:0] phase;
  reg [4:0] k;         // ENTER: bytes loaded so far; MIX: step 0..17; LOCK: k[0] = one wrap seen

  wire [7:0] t = top24[23:16];
  wire [7:0] u = top24[15:8];
  wire [7:0] m = top24[7:0];
  wire [7:0] t_rot = (t << ROT_T) | (t >> (4'd8 - ROT_T));
  wire [7:0] add_byte = (t_rot + u) ^ RC ^ {6'd0, k[3:2]};
  assign mix_byte = k[4] ? (t ^ m) : add_byte;     // steps 16 and 17 are the fold

  wire act = submit & en & (phase == ENTER);
  assign use_mix   = (phase == MIX);
  assign load_byte = act | (en & (phase == MIX));
  assign door_open = en & (phase == CHK) & match;
  assign wrong     = en & (phase == CHK) & ~match;
  assign lockout   = en & (phase == LOCK);

  always @(posedge clk) begin
    if (!rst_n) begin
      phase <= ENTER;
      k     <= 5'd0;
    end else begin
      case (phase)
        ENTER: if (act) begin
          k <= k + 5'd1;
          if (k[1:0] == 2'd3) begin           // the fourth byte went in: start mixing at step 0
            phase <= MIX;
            k     <= 5'd0;
          end
        end
        MIX: if (en) begin
          k <= k + 5'd1;
          if (k == 5'd17) phase <= CHK;       // the last byte is being written; compare next cycle
        end
        CHK: begin
          k <= 5'd0;
          phase <= match ? ENTER : LOCK;
        end
        default: if (wrap) begin              // LOCK: the second wrap of the free counter ends it
          k[0] <= ~k[0];
          if (k[0]) begin
            phase <= ENTER;
            k     <= 5'd0;
          end
        end
      endcase
    end
  end
endmodule
