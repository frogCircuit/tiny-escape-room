![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# Tiny Escape Room

A ten-room escape room in one Tiny Tapeout tile. The seven-segment display shows the room you are in. Each room
is a small hardware puzzle: a comparator, a state machine with a shortcut, a check-then-use race, a timing side
channel, a hidden debug command, an LFSR, a many-to-one mixer, a CRC forgery and a seed you have to rebuild.
Clear room 9 and the chip sends out a flag.

The source is public, and reading it is part of the game.

- [How it works and how to play](docs/info.md)
- [Architecture with diagrams](docs/architecture.md) (spoilers)
- [Running the tests and solver scripts](docs/solvers.md) (spoilers)
- [Basys 3 and Pico bench](docs/bench-pico.md)
- Area reports: [M2](docs/m2-synthesis.md), [M3](docs/m3-synthesis.md), [M4](docs/m4-synthesis.md),
  [M5](docs/m5-synthesis.md), [M6](docs/m6-synthesis.md)

## Layout

- `src/`: the design. `project.v` is the `tt_um_tiny_escape_room` top, and `src/rooms/` has one module per room.
- `test/`: cocotb testbench with a solver and negative tests for every room, plus full runs.
- `solver/`: host and Pico solver scripts.
- `fpga/basys3/`: Basys 3 wrapper for playtesting (not part of the submission).

## What is Tiny Tapeout?

Tiny Tapeout is an educational project that makes it easier and cheaper to get digital and analog designs made
on a real chip. See https://tinytapeout.com.
