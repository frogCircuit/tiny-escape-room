# M6: synthesis with all ten rooms (lean room 7)

Tiny Tapeout flow, one 1x1 tile, commit deedd13, branch m4-rooms.
Run: https://github.com/frogCircuit/tiny-escape-room/actions/runs/46359859453
(test, docs, gds, gl_test, precheck and viewer all passed; the gds job took about 52 minutes,
05:28 to 06:20 UTC.)

## Measured

| Item | M5 | M6 | Change |
|---|---|---|---|
| Total cells (excluding fill and tap) | 1261 | **1362** | +101 |
| Utilization | 75.029 % | **83.527 %** | +8.50 points |
| Wire length | 49111 um | 58803 um | +20 % |
| Flip-flops | 166 | 175 | +9 |
| Logic (combo 418, AND 137, NOR 102, mux 49, NAND 76, OR 57, inverter 34) | 761 | 873 | +112 |
| Physical overhead (delay/tie 136, buffers 76, clock delay 78, diode 24) | 334 | 314 | -20 |

## How room 7 got here

1. The full-spec room 7 (16-bit datapath, several rounds, its own 16-bit lockout counter) failed
   detailed placement (DPL-0036) at about 97 % estimated use. Raising PL_TARGET_DENSITY_PCT from
   60 to 80 did not help and was put back to 60.
2. The lean room 7 (one 8-bit adder working a byte per cycle through the shared register, the fold
   done by the shared comparator, the lockout timed by two free-counter wraps) failed placement by
   2 or 3 cells with round constants 0xC5, 0x5B and 0xA9.
3. Round constant 0x3D (T7 = 0xFF59) passed the full flow. The constant does not change the
   room's structure or difficulty; it only changes the netlist enough to give a different placement.

## What stands out

- The lean room 7 cost 101 cells, inside the 80 to 150 estimated in the M5 report.
- Utilization moved 0.084 points per added cell, close to the M4 rate (0.079) and about twice
  the M5 rate (0.043). Density costs more per cell as the tile fills.
- Utilization is 83.5 %, above the 80 % figure the M5 report used as a gate. The flow still
  placed, routed and passed precheck, so 80 % was a guess, not a hard limit. The margin that is
  left is unknown, and the near misses in step 2 show it is a few cells at most.
- Physical overhead fell by 20 cells while logic grew by 112. Not explained here; the
  gate-level tests in the flow passed, so the behaviour is right.

## What this means for M7

Treat the RTL as frozen. Any change to the Verilog, even a neutral one, can move placement back
into failure, and each retry costs about 52 minutes of flow. Changes to docs, info.yaml text and
solver scripts do not touch the netlist.
