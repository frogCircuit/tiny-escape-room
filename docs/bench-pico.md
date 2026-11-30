# Pico bench: TT-pin wiring and how to run

A Raspberry Pi Pico plays the whole game on the Basys 3 through the same pins the Tiny Tapeout
demo board has: `ui_in`, `uio`, `uo_out`, `clk`, `rst_n`. The script (`solver/pico_bench.py`)
only talks to a small `TTPins` class, so the same room logic can later run on the demo board
with real silicon by writing a `TTPins` for that board's API (not written; the demo board API
was not checked). The Pico owns the design clock, so room 3's one-cycle race and room 4's
busy-pin timing are exact, and every room is confirmed by the door pulse (`uio[6]`).

All glue is wrapper-only (`fpga/basys3/top.v`, "TT MODE"). The Tiny Tapeout design is unchanged.

## Wiring

This table is the wiring measured on the bench with `--wiretest` (not the order of the GPIO
numbers), and `solver/pico_bench.py` follows it. Change the wires or the table, but keep them equal.
The rst_n wire was not found at XA4_N; the test now also watches the other six JXADC pins to see
where it went.

Everything is on Pmod JB, JC and JXADC. Connect the Pico GND to any Pmod GND. Do not connect the
Pico 3V3 or VBUS to the Basys 3; both boards are 3.3 V. Pmod pin numbers skip GND and 3V3
(JB5, JB6, JB11, JB12, and the same on JC).

| Pico GPIO | Direction | TT signal | Basys 3 pin |
|---|---|---|---|
| GP0 | Pico -> FPGA | `ui_in[0]` | JC1 |
| GP2 | Pico -> FPGA | `ui_in[1]` | JC2 |
| GP4 | Pico -> FPGA | `ui_in[2]` | JC3 |
| GP6 | Pico -> FPGA | `ui_in[3]` | JC4 |
| GP1 | Pico -> FPGA | `ui_in[4]` | JC7 |
| GP3 | Pico -> FPGA | `ui_in[5]` | JC8 |
| GP5 | Pico -> FPGA | `ui_in[6]` | JC9 |
| GP7 | Pico -> FPGA | `ui_in[7]` | JC10 |
| GP8 | Pico -> FPGA | `uio[0]` submit | JB1 |
| GP10 | Pico -> FPGA | `uio[1]` serial data in | JB2 |
| GP12 | Pico -> FPGA | `uio[2]` serial clock in | JB3 |
| GP14 | FPGA -> Pico | `uio[3]` busy | JB4 |
| GP9 | FPGA -> Pico | `uio[4]` serial out | JB7 |
| GP11 | FPGA -> Pico | `uio[6]` door pulse | JB8 |
| GP13 | FPGA -> Pico | `uio[7]` wrong-code pulse | JB9 |
| GP15 | FPGA -> Pico | `uio[5]` buzzer | XA1_P |
| GP22 | Pico -> FPGA | `clk` | JB10 |
| GP26 | Pico -> FPGA | `rst_n` (active low) | XA4_N (not found yet, see below) |
| GND | | | any Pmod GND |

Not wired: `uo_out` (the seven-segment display stays on the board only). The buzzer is also still on the board's JA8.

Notes:
- FPGA pins, checked against Digilent's Basys-3-Master.xdc: JC1 K17, JC2 M18, JC3 N17, JC4 P18,
  JC7 L17, JC8 M19, JC9 P17, JC10 R18, JB1 A14, JB2 A16, JB3 B15, JB4 B16, JB7 A15, JB8 A17,
  JB9 C15, JB10 C16, XA1_P J3, XA4_N N1.
- Unverified: which numbered pin on the JXADC header is XA1_P and so on (check the Basys 3
  reference manual), and whether the XADC header pins have anything on the board in series.
- The wrapper pulls the inputs down (`rst_n` up) and ignores all of them while SW7 is down, so an
  unplugged pin can not submit or reset the game.

## Switches (Basys 3)

- SW7 up: TT mode. The Pico drives the design and owns the clock (SW1 is not needed).
- SW7 down: hand play only; the Pmod pins are ignored.

## Hardware check, then run

1. Wire it, GND first. Pico plugged in, SW7 up.
2. Loopback test: proves each of the 13 Pico-to-FPGA wires and the 5 FPGA-to-Pico wires one at a
   time, and says what is wrong (open, swapped, shorted). It needs its own bitstream:

       cd fpga/pico_wiretest && apio upload
       python3 solver/pico_run.py --wiretest

   LED0 to LED12 on the board also show the 13 inputs live (rst_n inverted).
3. Game check: puts the game back and checks the signals the game itself drives (clock and reset,
   submit and ui_in through a wrong code, the wrong pulse, the buzzer toggling, the door pulse):

       cd fpga/basys3 && apio upload
       python3 solver/pico_run.py --gamecheck

4. Play the game:

       python3 solver/pico_run.py --check              # copy files, import only, no GPIO touched
       python3 solver/pico_run.py                      # rooms 0 to 9, each confirmed by its door pulse

busy and serial out are proven by the loopback test and then used by the full run (rooms 4 to 8).
Room 7 is solved on the Mac: `pico_run.py` runs `solver/room7.py` (z3 on the constants read from
the Verilog), prints the 32-bit input, and passes it to the Pico, which enters it as four bytes
(`--room7 HEX` overrides). The run waits a random 0 to 20000 clock cycles before
room 0 (`--jitter N`, `--jitter 0` for none), so each run gets a different seed; `--wait N` waits
exactly N cycles to aim at a seed (on this bench the seed with no wait is 10, so `--wait 65525` gives
0xFFFF and `--wait 65526` gives 0x0000). Room 9 needs the seed bytes from rooms 4 and 6, so a run
that starts later than room 4 cannot play it. Starting later (`--first 5`) skips the reset, so the
display must already show that room.

Room 9 prints the seed it entered, the flag (`COCO-CAFE`) and the run code (the seed xor 0xA53C).

## What was checked without the board

- `fpga/basys3/top_tb.v`: with SW7 up, the external pins play rooms 0 to 3 (including the room 3
  race at delay 3), the wrong and door pulses appear on their pins, the clock only moves when
  `clk` toggles, and with SW7 down all external activity is ignored.
- `solver/pico_bench.py` was run unchanged against the RTL in Icarus (a fake `machine.Pin` drives a
  testbench): rooms 0 to 8 all open, including the room 4 password recovered from busy-pin
  timing alone. There the room 3 race window was at 4 cycles, not the 3 the cocotb test and the
  wrapper testbench use, so the script scans delays 1 to 8, as a player would. Why the setups
  differ is not explained yet.
- `fpga/pico_wiretest/wiretest.v` and `solver/pico_wiretest.py` were run together in Icarus: a correct
  setup passes, and crossed `ui_in` wires plus an open serial clock are each reported.
  `gamecheck` passes against the RTL (the buzzer wire sees edges within 1000 cycles in that setup).
- Not tested: the script on the Pico itself, MicroPython compatibility of `room6.py` and
  `room8.py`, and anything on the board.
