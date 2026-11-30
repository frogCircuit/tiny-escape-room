# M5: synthesis after rooms 0 to 9 (room 7 is still a stub)

Tiny Tapeout flow, one 1x1 tile, commit bd73b0a, branch m4-rooms.
Run: https://github.com/frogCircuit/tiny-escape-room/actions/runs/46349205915
(test, docs, gds all passed; the gds job took 50 minutes, 03:47 to 04:37 UTC. The M4 run time was
not recorded, so how much slower this is cannot be stated.)

## Measured

| Item | M4 | M5 | Change |
|---|---|---|---|
| Total cells (excluding fill and tap) | 1097 | **1261** | +164 |
| Utilization | 68.04 % | **75.029 %** | +6.99 points |
| Wire length | 29812 um | 49111 um | +65 % |
| Flip-flops | 163 | 166 | +3 |
| Logic (combo 385, AND 102, NOR 89, mux 35, NAND 50, OR 70, inverter 30) | 654 | 761 | +107 |
| Physical overhead (delay/tie 166, buffers 69, clock delay 84, diode 15) | 280 | 334 | +54 |

## What stands out

- Room 9 cost 164 cells, more than the 50 to 100 the spec estimated and the 1.6 times scaling
  used since M4 would suggest (80 to 160). The flag ROM (88 bits), the run-code xor and the
  seed compare are all logic, and the overhead grew by 54 as the tile filled.
- Wire length grew 65 % for 15 % more cells. Routing is getting harder, which fits the long
  build. It still placed and routed at 75 %.
- Utilization moved 0.043 points per added cell this time, against 0.079 in the M4 report. Both
  rates are used below because neither is known to hold at higher density.
- Flip-flops grew by 3, not the 10 room 9 declares (second, chk, won, a 7-bit counter). Not
  explained here; the gate-level tests in the flow passed, so the behaviour is right.

## What is left

Headroom to the 80 % gate: 4.97 points, which is about 117 cells at 0.043 points per cell, or
about 63 cells at 0.079.

| Room 7 option | Cells (M4 estimate) | Utilization at 0.043 | at 0.079 |
|---|---|---|---|
| as specified: several rounds, own 16-bit lockout counter | 200 to 350 | 83.5 to 90 % | 91 to 103 % |
| lean: one round, lockout timed by the free counter | 80 to 150 | 78.4 to 81.4 % | 81.3 to 86.9 % |

Reserve cuts (M4 estimates): animation detail 3 to 5 points, buzzer 1 to 1.5 points. The
figure-8 win animation is not built and should stay unbuilt.

## Reading against the owner's decision (Nov 15)

No cuts until all rooms are built and the flow fails to fit. Nothing has failed yet. Room 7 as
specified is very unlikely to fit; the lean room 7 may or may not. If the flow fails to place
or route, the first remedy is raising PL_TARGET_DENSITY_PCT, then the cut list.
