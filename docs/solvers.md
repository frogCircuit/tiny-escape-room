# Running the tests and the solver scripts

Spoilers: these scripts win every room.

## Simulation (cocotb)

The testbench plays each room from reset, runs negative tests, and plays the whole game from room 0 to the flag
for several seeds, including `0x0000` and `0xFFFF`.

    source scripts/sim-env.sh
    cd test && make -B

It needs cocotb and Icarus Verilog (see `test/requirements.txt`). The room 7 test uses z3 if it is installed and
falls back to solving by inversion when it is not.

## Room 7 alone

    python3 solver/room7.py

This reads the round constants and the target from `src/rooms/room7.v`, solves the mixer with z3, and prints four
bytes to submit, first byte first. Without z3 it solves the mixer by running it backwards (only the final fold is
many-to-one).

## On hardware: a Raspberry Pi Pico

`solver/pico_run.py` copies the solver to a Pico running MicroPython and plays the game through it. The Pico is
wired like the demo board RP2040: it drives `clk`, `rst_n`, `ui_in`, submit and the serial input pins, and reads
busy, serial out, the buzzer and the door and wrong pulses. The wiring table for the Basys 3 bench is in
`docs/bench-pico.md`.

    python3 solver/pico_run.py --check       # copy files and import only, no GPIO touched
    python3 solver/pico_run.py --gamecheck   # check clock, reset, submit, pulses and buzzer
    python3 solver/pico_run.py               # rooms 0 to 9, each confirmed by its door pulse

Options:

- `--first N --last M`: play only some rooms. Starting later than room 0 skips the reset, so the display must
  already show room N. Room 9 needs rooms 4 and 6 in the same run.
- `--jitter N`: wait a random 0 to N clocks before room 0, so each run gets a different seed (default 20000).
- `--wait N`: wait exactly N clocks instead, to aim at a seed.
- `--show S`: run the clock freely for S seconds after each room, to watch the animation and hear the chime.
- `--room7 HEX`: give the room 7 input instead of solving it on the host.

At the end the run prints the seed, the flag (`COCO-CAFE`) and the run code (the seed xor `0xA53C`).

On a real Tiny Tapeout chip, the pin numbers in `TTPins` in `solver/pico_bench.py` need to match the demo board's
RP2040 wiring. That has not been checked against a real board (unverified).
