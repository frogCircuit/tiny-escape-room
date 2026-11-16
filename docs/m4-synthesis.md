# M4: synthesis after rooms 0 to 8 (room 7 is a stub)

Tiny Tapeout flow (ttsky26d gds action), one 1x1 tile, 20 ns clock target.
Run: https://github.com/frogCircuit/tiny-escape-room/actions/runs/43800905699
(test, docs, gds, precheck, gate-level test, viewer: all passed).

## Measured

| Item | M3 | M4 | Change |
|---|---|---|---|
| Total cells (excluding fill and tap) | 730 | **1097** | +367 |
| Utilization | 47.20 % | **68.04 %** | +20.8 points |
| Wire length | 17520 um | 29812 um | |
| Flip-flops | 112 | 163 | +51 |
| Logic (combo 315, AND 110, NOR 82, mux 42, NAND 39, OR 36, inverter 30) | 443 | 654 | +211 |
| Physical overhead (delay/tie 152, buffers 68, clock delay 59, diode 1) | 175 | 280 | +105 |
| Timing slack | not seen | not seen | |

## The projection was wrong

The M3 report projected 860 to 930 cells and 56 to 62 % for this stage. The result is
1097 cells and 68 %.

- Flip-flops matched exactly: room 6 adds 23, room 8 adds 19, `seed[7:0]` returns 8.
- Room logic came in about 1.6 times the estimate.
- Physical overhead grew by 105 cells, three times what was modelled (35). Buffers and
  hold-fix delay cells grow faster as the tile fills.
- Measured cost per added logic or flip-flop cell, overhead included: about 0.079
  utilization points. This replaces the older per-cell figures.

## Where the area is (local generic synthesis, shares only)

| Block | Share |
|---|---|
| room 8 (CRC, state machine) | 12.6 % |
| shared shift register and comparator | 12.0 % |
| animation and buzzer | 11.3 % |
| constants, including the room 4 adder | 11.3 % |
| room 4 | 11.2 % |
| room 6 | 9.1 % |
| room 5 | 8.4 % |
| free counter | 4.9 % |
| room 1 | 4.3 % |
| everything else | about 13 % |

Generic gates are not SkyWater cells; the shares, not the counts, are the useful part.

## What is left and what fits

Headroom to the 80 % gate: about 12 points, which is about 150 logic or flip-flop cells
at 0.079 points each. Rooms 7 and 9 must fit in that, minus the room 7 stub.

Estimates for the remaining rooms (logic plus flip-flops, already scaled up for the
under-estimate seen in M4):

| Room | Option | Cells |
|---|---|---|
| 7 | as specified: several mixer rounds, its own 16-bit lockout counter | 200 to 350 |
| 7 | lean: one mixer round, lockout timed by the free counter rolling over twice | 80 to 150 |
| 9 | seed check reusing the shared register and comparator, small flag shifter | 50 to 100 |
| 9 | victory screen (cut order item 4) | 10 to 20 |

| Combination | Added cells | Final utilization |
|---|---|---|
| room 7 as specified + room 9 seed check | 245 to 445 | 88 to 103 % (does not fit) |
| room 7 lean + room 9 seed check | 130 to 250 | 78 to 88 % |
| room 7 lean + room 9 victory screen | 85 to 165 | 75 to 81 % |

Reserve cuts, rough savings: animation detail (drop the reset chase and the door chase,
keep the blink and the decimal point) about 3 to 5 points; buzzer about 1 to 1.5 points.

## Reading against the gate

The gate is passed: even the leanest full ten-room design lands at or above 80 %.
The flow has only been seen to pass at 68 %; how far above 80 % this tile still places
and routes is not known.

## Recommendation (the owner decides)

1. Keep ten rooms, but build both remaining rooms lean, in the existing order:
   room 9 first (M5) as a seed check on the shared register and comparator, then
   measure, then size room 7 (M6) to whatever budget is left.
2. Room 7 lean design, a spec change to confirm: one mixer round, and a lockout that
   lasts until the free counter has rolled over twice (65,536 to 131,071 cycles, so
   always at least the specified 65,000) instead of its own 16-bit counter.
3. Hold the animation simplification in reserve; apply it only if the M5 measurement
   says room 7 will not fit.
4. Alternative that removes the risk: a 1x2 tile. Its price and availability on this
   shuttle are not checked.

## Decision (owner, Nov 15)

No cuts until all rooms are built and a measurement shows the design does not fit.
Rooms 7 and 9 are built as specified. Utilization cannot pass 100 %; the practical
trigger is the flow failing to place or route. If that happens, the first step is the
config's own remedy (raise `PL_TARGET_DENSITY_PCT`), then the cut list or a larger tile.
