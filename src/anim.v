/*
 * Hardware idea: a tiny animation player. A mode register and a step counter walk
 * through a frame table: a door opening chases one segment around a to f once, a
 * wrong code blinks every segment twice, and after reset there is one silent chase.
 * Otherwise the display just shows the room digit (with the decimal point lit after
 * a door opened, until the next try). The buzzer pin gets a tone taken straight
 * from free-running counter bits: a rising three-note chime for a door (each note an
 * octave above the last, two steps each), a short low buzz for a wrong code, silence
 * otherwise. The step tick is the counter's terminal count, so one step lasts
 * 2^TICK_BITS clocks. Animations never gate any input.
 */
`default_nettype none

module anim #(
    parameter TICK_BITS = 16         // one animation step = 2^TICK_BITS clocks (at least 9)
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] free_cnt,
    input  wire        submit,       // a new try clears the decimal point
    input  wire        door,         // pulse: a door opened
    input  wire        wrong,        // pulse: wrong code
    input  wire        lockout,      // room 7 lockout: only segment g, and a drone
    input  wire [6:0]  idle_seg,     // the room digit, segments g..a (active high)
    output wire [7:0]  seg_out,      // {dp, g..a}
    output wire        buzzer
);
  localparam [1:0] IDLE = 2'd0, DOOR = 2'd1, WRONG = 2'd2;

  wire tick = &free_cnt[TICK_BITS-1:0];

  reg [1:0] mode;
  reg [2:0] step;
  reg       dp_flag;   // decimal point after a door opened
  reg       quiet;     // the reset chase makes no sound

  always @(posedge clk) begin
    if (!rst_n) begin
      mode    <= DOOR;     // short chase after reset: one lap, silent
      step    <= 3'd0;
      dp_flag <= 1'b0;
      quiet   <= 1'b1;
    end else begin
      if (submit) dp_flag <= 1'b0;
      if (door) begin
        mode <= DOOR; step <= 3'd0; dp_flag <= 1'b0; quiet <= 1'b0;
      end else if (wrong) begin
        mode <= WRONG; step <= 3'd0; quiet <= 1'b0;
      end else if (tick) begin
        case (mode)
          DOOR: begin
            if (step == 3'd5) begin
              step    <= 3'd0;
              mode    <= IDLE;
              dp_flag <= ~quiet;
            end else step <= step + 3'd1;
          end
          WRONG: begin
            if (step == 3'd7) mode <= IDLE;
            else step <= step + 3'd1;
          end
          default: ;
        endcase
      end
    end
  end

  reg [7:0] seg_anim;
  always @* begin
    case (mode)
      DOOR:    seg_anim = {1'b0, 7'd1 << step};             // one segment, a..f
      WRONG:   seg_anim = step[1] ? 8'h00 : 8'hFF;          // blink twice (dp too)
      default: seg_anim = {dp_flag, idle_seg};
    endcase
  end
  assign seg_out = lockout ? 8'h40 : seg_anim;               // lockout: only segment g

  // Tones from free counter bits, chosen relative to the step tick so the sound keeps
  // its shape if TICK_BITS changes. At TICK_BITS = 16 and a 1 MHz clock the chime is
  // 0.98 kHz (bit 9), 1.95 kHz (bit 8), 3.9 kHz (bit 7), rising, and the wrong-code
  // buzz is 245 Hz (bit 11) for the first blink only, about 0.1 s.
  wire note1 = free_cnt[TICK_BITS-7];
  wire note2 = free_cnt[TICK_BITS-8];
  wire note3 = free_cnt[TICK_BITS-9];
  wire buzz  = free_cnt[TICK_BITS-5];

  wire chime = (step[2:1] == 2'd0) ? note1 :
               (step[2:1] == 2'd1) ? note2 : note3;

  wire drone = free_cnt[TICK_BITS-7];     // the lockout drone: a steady tone, 0.98 kHz at 1 MHz
  assign buzzer = lockout ? drone :
                  ~quiet & ((mode == DOOR)  ? chime :
                            (mode == WRONG) ? (buzz & (step[2:1] == 2'b00)) : 1'b0);
endmodule
