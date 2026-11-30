/*
 * Room 7, Server closet. Hardware idea: a small mixer the player has to invert with a solver.
 * Four submits load a 32-bit input into the shared shift register (first byte first). Then one
 * 16-bit adder is reused for four rounds that rewrite the register in place:
 *     A = A + rotl(B, ROT_B)
 *     B = B ^ rotl(A, ROT_A) ^ RC ^ round
 * and an xor folds the two halves, result = A ^ B, which the shared comparator checks against
 * the constant T7 (consts.v). The fold throws 16 bits away, so the mixer cannot be run
 * backwards; a solver can still find an input that hits T7. A miss starts a 16-bit lockout
 * counter that ignores all input (only segment g lit and a drone on the buzzer, see anim.v).
 * The constants below are read by solver/room7.py, which models the same rounds.
 */
`default_nettype none

module room7 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        submit,
    input  wire        en,
    input  wire        match,      // (shift_q[31:16] ^ shift_q[15:0]) == T7, from the shared comparator
    input  wire [31:0] shift_q,    // the shared register: input, then the mixer state
    output wire        load_byte,  // push ui_in into the shared register
    output wire        mix_en,     // rewrite the shared register with one round
    output wire [31:0] mix_q,      // the register after one round
    output wire        door_open,
    output wire        wrong,
    output wire        lockout     // the lockout counter is running
);
  localparam [4:0]  ROT_B = 5'd5;      // rotate amount for B, added into A
  localparam [4:0]  ROT_A = 5'd11;     // rotate amount for A, xored into B
  localparam [15:0] RC    = 16'h9E37;  // round constant; the round number is xored into its low bits

  localparam [1:0] ENTER = 2'd0, MIX = 2'd1, CHK = 2'd2, LOCK = 2'd3;

  reg [1:0]  phase;
  reg [1:0]  n;        // ENTER: bytes loaded so far; MIX: round number
  reg [15:0] lcnt;     // lockout counter

  wire [15:0] a = shift_q[31:16];
  wire [15:0] b = shift_q[15:0];

  // one round
  wire [15:0] b_rot  = (b << ROT_B) | (b >> (5'd16 - ROT_B));
  wire [15:0] a_new  = a + b_rot;
  wire [15:0] a_rot  = (a_new << ROT_A) | (a_new >> (5'd16 - ROT_A));
  wire [15:0] b_new  = b ^ a_rot ^ RC ^ {14'd0, n};
  assign mix_q = {a_new, b_new};

  wire act = submit & en & (phase == ENTER);
  assign load_byte = act;
  assign mix_en    = en & (phase == MIX);
  assign door_open = en & (phase == CHK) & match;
  assign wrong     = en & (phase == CHK) & ~match;
  assign lockout   = en & (phase == LOCK);

  always @(posedge clk) begin
    if (!rst_n) begin
      phase <= ENTER;
      n     <= 2'd0;
      lcnt  <= 16'd0;
    end else begin
      case (phase)
        ENTER: if (act) begin
          n <= n + 2'd1;
          if (n == 2'd3) phase <= MIX;       // the fourth byte went in; n wraps to 0 for round 0
        end
        MIX: begin
          n <= n + 2'd1;
          if (n == 2'd3) phase <= CHK;       // round 3 is being written; compare next cycle
        end
        CHK: begin
          if (match) begin
            phase <= ENTER;
          end else begin
            phase <= LOCK;
            lcnt  <= 16'd0;
          end
        end
        default: begin                       // LOCK: count 65,536 cycles, then listen again
          lcnt <= lcnt + 16'd1;
          if (lcnt == 16'hFFFF) phase <= ENTER;
        end
      endcase
    end
  end
endmodule
