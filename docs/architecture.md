# How Tiny Escape Room works

This page shows how the design is built and how its parts connect, as submitted (commit `5ad48fd`). The
diagrams are drawn from the Verilog in `src/`. Spoilers: it explains how every room is won.

Size: 19 modules, 1033 lines of Verilog, 175 flip-flops, 1362 cells, 83.5 % of one Tiny Tapeout tile.

## 1. The big picture

Ten small puzzles sit behind one 4-bit room counter. A room only reacts when the counter equals its number.
Clearing it adds one to the counter. All rooms share one 32-bit shift register and one 16-bit comparator,
which is why ten rooms fit in one tile.

```mermaid
flowchart TB
    subgraph PINS_IN["Input pins"]
        direction LR
        UI["ui_in 7:0<br/>switches"]
        SUB["uio 0<br/>submit"]
        SER["uio 1, uio 2<br/>serial data, clock"]
    end

    subgraph SYNC["Synchronizers"]
        direction LR
        SE["submit_edge<br/>one-cycle pulse"]
        SI["serial_in<br/>strobe + bit"]
    end

    subgraph CORE[" "]
        direction LR
        RC["room_ctrl<br/>room counter 0..9"]
        R["room0 ... room9<br/>only the enabled room acts"]
        subgraph SHARED["Shared datapath"]
            SR["shared_regs<br/>32-bit shift register<br/>+ 16-bit comparator"]
            K["consts<br/>expected value"]
            FC["free_counter<br/>16 bits"]
            SEED["seed register"]
        end
    end

    subgraph OUT["Output side"]
        direction LR
        DISP["display<br/>digit to segments"]
        AN["anim<br/>animation + buzzer"]
    end

    SUB --> SE
    SER --> SI
    SE -- submit --> R
    SI -- "strobe, bit" --> R
    UI --> R
    R -- door_open --> RC
    RC -- "en 9:0, room" --> R
    R <-- "load, shift / match" --> SR
    K --> SR
    FC --> SEED --> K
    RC -- room --> K
    RC -- room --> DISP
    R -- "door, wrong, lockout" --> AN
    FC --> AN
    DISP --> AN
    AN --> SEG["uo_out 7:0: segments + dp"]
    AN --> BUZ["uio 5: buzzer"]
    R --> RO["uio 3 busy, uio 4 serial out,<br/>uio 6 door, uio 7 wrong"]
```

The serial bits also go straight into the shift register, and `ui_in` also goes into it and the comparator.
Those wires are left out above to keep it readable; section 3 shows them.

## 2. Pins

| Pin | Direction | Signal | Used by |
| --- | --- | --- | --- |
| `ui_in[7:0]` | in | switch code or data byte | rooms 0, 1, 3, 4, 7, 8, 9 |
| `uio[0]` | in | submit, rising edge | every room |
| `uio[1]` | in | serial data | rooms 2, 5, 6 |
| `uio[2]` | in | serial clock, data sampled on its rising edge | rooms 2, 5, 6, 8, 9 |
| `uio[3]` | out | busy, the timing leak | room 4 |
| `uio[4]` | out | serial out | rooms 5, 6, 8, 9 |
| `uio[5]` | out | buzzer | animations |
| `uio[6]` | out | door-opened pulse | every room |
| `uio[7]` | out | wrong-code pulse | every room |
| `uo_out[6:0]` | out | segments a to g | display |
| `uo_out[7]` | out | decimal point, lit after a door opens | display |

`uio_oe = 8'b1111_1000`. The RP2040 on the demo board drives `clk` and `rst_n`.

## 3. The shared parts

### Turning pins into clean events

Pins change at any time, so each one goes through two flip-flops before the design uses it. A third flip-flop
holds the previous value, and "now high, before low" is a one-cycle pulse.

```mermaid
flowchart TB
    BTN["uio 0"] --> F1["flop"] --> F2["flop"] --> P["prev flop"]
    F2 --> AND["F2 and not prev"]
    P --> AND
    AND --> PULSE["submit<br/>one clock per press"]
```

`serial_in` does the same for the serial clock and passes the data bit through the same two flops, so the bit
lines up with the clock edge it belongs to.

### The room counter

```mermaid
flowchart TB
    RST(["reset"]) --> ROW1
    subgraph ROW1["rooms 0 to 4"]
        direction LR
        R0["room 0"] --> R1["room 1"] --> R2["room 2"] --> R3["room 3"] --> R4["room 4"]
    end
    subgraph ROW2["rooms 5 to 9"]
        direction LR
        R5["room 5"] --> R6["room 6"] --> R7["room 7"] --> R8["room 8"] --> R9["room 9"]
    end
    ROW1 -- "room 4 to room 5" --> ROW2
    ROW2 -- "room 9 cleared" --> WON(["won: display F"])
```

Each arrow is one `door_open` pulse from the room it leaves.

`en = 1 << room` gives every room its own enable bit. A room that is not enabled ignores all input, so the room
counter is the only progress gate.

### Shift register and comparator

The 32-bit register has two ways in: one bit enters at the bottom (serial rooms), or a whole byte enters at the
bottom and everything moves up eight places (byte rooms). Byte mode wins if both are asked for at once.

```mermaid
flowchart TB
    subgraph REG["shift_q 31:0"]
        direction LR
        B3["31:24"] --- B2["23:16"] --- B1["15:8"] --- B0["7:0"]
    end
    BIT["serial bit<br/>rooms 2, 5<br/>room 8 shifts zeros"] -- "bit mode" --> B0
    BYTE["ui_in<br/>or room 7's mixer byte"] -- "byte mode" --> B0
    REG --> MUX{"comparator input<br/>chosen by room"}
    UI["ui_in"] --> MUX
    R4B["room 4 byte under test"] --> MUX
    MUX --> EQ["=="]
    EXP["consts: expected"] --> EQ
    EQ --> M["match"]
```

| Active room | Comparator compares | With (from `consts`) |
| --- | --- | --- |
| 0 | `ui_in` | `K0 = 0x3C` |
| 1 | `ui_in` | `0x11`, `0x6E`, `0xA4`, `0xD9` by state |
| 2 | `shift_q[15:0]` | `K2 = 0xB3A5` |
| 4 | the byte under test | `(seed_hi ^ 0x5C) + i * 0x11` |
| 5 | `shift_q[7:0]` | `0xA5`, then `0x5A` |
| 7 | `shift_q[15:0]` | `T7 = 0xFF59` |
| 8 | `shift_q[7:0]` | the CRC room 8 computed |
| 9 | `shift_q[15:0]` | the seed register |

Rooms 3 and 6 do not use the comparator.

### The free counter does four jobs

```mermaid
flowchart LR
    FC["free_counter<br/>+1 every clock"] --> S["seed: copied when room 0 opens"]
    FC --> T["animation step: one tick per 65,536 clocks"]
    FC --> TONE["buzzer tones: counter bits 7, 8, 9, 11"]
    FC --> L["room 7 lockout: ends on the second wrap"]
```

## 4. The seed chain

The source is public, so every constant can be read. The only thing that differs per run is the 16-bit seed:
the free counter's value at the moment room 0 opens, which depends on when the player pressed submit.

```mermaid
flowchart LR
    FC["free counter"] -- "room 0 opens" --> SEED["seed 15:0"]
    SEED -- "high byte" --> R4["room 4 password<br/>P i = seed_hi xor 0x5C + i x 0x11"]
    SEED -- "low byte" --> R6["room 6 LFSR load<br/>seed_lo xor 0x96, seed_lo"]
    R4 -. "player reads P 0<br/>seed_hi = P 0 xor 0x5C" .-> R9["room 9<br/>enter the whole seed"]
    R6 -. "player recovers the LFSR state<br/>its low byte is seed_lo" .-> R9
    SEED --> R9
    R9 --> FLAG["flag: COCO-CAFE<br/>+ run code seed xor 0xA53C"]
```

## 5. The rooms

Every room outputs `door_open` and `wrong`, one-cycle pulses that go to the room counter and the animation.

### Room 0, Cell door: a comparator

`ui_in == 0x3C` on a submit opens the door. The same edge copies the free counter into the seed register.

```mermaid
flowchart LR
    UI["ui_in"] --> EQ{"== 0x3C ?"}
    S["submit"] --> EQ
    EQ -- yes --> D["door_open<br/>seed = free counter"]
    EQ -- no --> W["wrong"]
```

### Room 1, Corridor: a state machine with a shortcut

```mermaid
stateDiagram-v2
    direction LR
    [*] --> S0
    S0 --> S1: 0x11
    S1 --> S2: 0x6E
    S2 --> S3: 0xA4
    S3 --> Open: 0xD9
    S1 --> S3: 0xFE shortcut
    S0 --> S0: wrong code
    S1 --> S0: wrong code
    S2 --> S0: wrong code
    S3 --> S0: wrong code
```

### Room 2, Intercom: a serial frame

Each rising edge of the serial clock shifts one bit in, MSB first. Submit ends the frame and compares the low
16 bits with `0xB3A5`.

```
serial clk  _|‾|_|‾|_|‾|_ ... _|‾|_________
serial data  b15 b14 b13  ...  b0
submit      ____________________|‾‾|_______   compare shift_q[15:0] with 0xB3A5
```

### Room 3, Vault: time of check, time of use

Two registers, one clock apart. The check flag is set from `ui_in` on cycle T; the store register takes
`ui_in` on cycle T+1, whatever it is by then. Only the high nibble is used.

```mermaid
flowchart LR
    UI["ui_in 7:4"] --> CHK{"== 0 ?<br/>value below 0x10"}
    SUB["submit"] --> CHK
    CHK --> FLAG["flag register<br/>cycle T"]
    FLAG -- "enables" --> ST["store register<br/>cycle T+1"]
    UI --> ST
    ST --> OPEN{"== F ?<br/>value 0xF0 or more"}
    OPEN -- yes --> D["door_open"]
```

```
clk        _|‾‾|__|‾‾|__|‾‾|__
ui_in      =0x05=X===0xF5=====      pass the check small, then switch before the next edge
submit     _|‾‾‾‾‾|___________
flag       ______|‾‾‾|________      check passed at T
store      ==========X=0xF_===      loaded at T+1 with the new value: door opens
```

(Simplified: `submit` here is the pulse the room sees. The submit pin passes through the synchronizer first,
so the button goes high a few clocks before T. `ui_in` goes into this room directly.)

With a free-running fast clock this is nearly impossible. With a single-stepped clock it is easy.

### Room 4, Guard: a timing side channel

Four submits push four bytes into the register. A loop then checks one byte every 16 cycles, with busy high, and
stops at the first wrong byte.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Enter
    Enter --> Enter: submit, byte 1..3
    Enter --> Check: 4th byte
    Check --> Check: 16 cycles, byte right, next byte
    Check --> Enter: byte wrong, busy drops, wrong
    Check --> Open: 4th byte right
```

```
busy, 0 bytes right  _|‾‾‾‾16‾‾‾‾|________________________________
busy, 1 byte right   _|‾‾‾‾16‾‾‾‾‾‾‾‾32‾‾‾‾|______________________
busy, 2 bytes right  _|‾‾‾‾16‾‾‾‾‾‾‾‾32‾‾‾‾‾‾‾‾48‾‾‾‾|____________
```

Every extra 16 cycles of busy means one more correct leading byte, so the password falls one byte at a time
(at most 4 x 256 tries). The password is `P[i] = (seed_hi ^ 0x5C) + i * 0x11`, so `P[0]` gives away `seed_hi`.

### Room 5, Hatch: a hidden debug command

A bit counter cuts the serial stream into bytes. The undocumented byte `0xA5` connects a 16-bit status word to
serial out, one bit per serial clock. The word is `{room, 00, state, 0x5A}`, and its low byte is the second
command.

```mermaid
stateDiagram-v2
    [*] --> WaitA5
    WaitA5 --> WaitA5: other byte, wrong
    WaitA5 --> Dump: 0xA5
    Dump --> Wait5A: 16 bits sent on uio 4
    Wait5A --> WaitA5: other byte, wrong
    Wait5A --> Open: 0x5A
```

A submit in this room forgets a partial byte and goes back to waiting for `0xA5`, so a misaligned stream can be
recovered.

### Room 6, Radio room: an LFSR stream cipher

A 16-bit Galois LFSR (taps 16, 14, 13, 11, mask `0xB400`), loaded with `{seed_lo ^ 0x96, seed_lo}` when the room
opens. Each serial clock steps it once. The bit that falls out is the keystream bit.

```mermaid
flowchart LR
    IN["bit sent<br/>uio 1"] --> X(("xor"))
    L["LFSR<br/>16 bits"] -- "keystream bit = bit falling out" --> X
    X --> OUT["ciphertext<br/>uio 4"]
    SC["serial clock"] -- "step once" --> L
```

```mermaid
stateDiagram-v2
    [*] --> Encrypt: room opens, LFSR loaded from seed_lo
    Encrypt --> Encrypt: each bit, out = bit xor keystream
    Encrypt --> Answer: submit
    Answer --> Answer: 16 bits, each compared with keystream
    Answer --> Open: all 16 right
    Answer --> Encrypt: any wrong, wrong pulse
```

Send zeros and the output is the keystream itself. 32 keystream bits pin down the 16-bit state. Step it forward to
predict the next 16 bits, and step it back to the load value to get `seed_lo`.

### Room 7, Server closet: a many-to-one mixer with a lockout

Four submits load four bytes. Then one 8-bit adder works through 18 steps, one per cycle, using the shared
register as its working memory: each step reads the top bytes and pushes a new byte in at the bottom.

```mermaid
flowchart LR
    subgraph REG["shared register, read the top"]
        T["t = byte 31:24"]
        U["u = byte 23:16"]
        M["m = byte 15:8"]
    end
    T --> ROT["rotate left 3"]
    ROT --> ADD(("+"))
    U --> ADD
    ADD --> XR(("xor 0x3D<br/>xor pass number"))
    T --> FX(("xor"))
    M --> FX
    XR -- "steps 0 to 15" --> SEL{"step"}
    FX -- "steps 16, 17: fold" --> SEL
    SEL --> PUSH["push the byte in at 7:0"]
```

```mermaid
stateDiagram-v2
    [*] --> Enter
    Enter --> Mix: 4th byte
    Mix --> Check: after 18 steps
    Check --> Open: low 16 bits == 0xFF59
    Check --> Lock: no match
    Lock --> Enter: free counter wraps twice
```

During the lockout (65,537 to 131,072 clocks) input is ignored, only segment g is lit and the buzzer drones.
Reset clears it. Every add step can be undone, so only the two fold steps lose information. Solve it with z3
(`solver/room7.py`), or run it backwards by hand.

### Room 8, Archive: CRC forgery

Four submits load a message. The CRC-8 (poly `0x07`, init `0x5B`) is computed one bit per cycle by shifting the
register. If the message does not start with `0xAD`, the tag comes out on serial out. If it does, the chip
waits for you to submit the tag and checks it.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Enter
    Enter --> Compute: 4th byte
    Compute --> Tag: 32 cycles, first byte is not 0xAD
    Compute --> WaitTag: 32 cycles, first byte is 0xAD
    Tag --> Tag: serial clock shifts the tag out
    Tag --> Enter: submit starts a new message
    WaitTag --> Open: submitted tag == CRC
    WaitTag --> Enter: wrong tag
```

```mermaid
flowchart LR
    M1["m1"] --> T1["tag 1"]
    M2["m2"] --> T2["tag 2"]
    M3["m3"] --> T3["tag 3"]
    T1 --> XT(("xor"))
    T2 --> XT
    T3 --> XT
    XT --> F["forged tag for m1 xor m2 xor m3<br/>a message starting with 0xAD"]
```

CRC is linear, so with equal lengths and the same init, the tag of `m1 ^ m2 ^ m3` is the xor of the three tags.

### Room 9, Exit: rebuild the seed

Two submits load the seed guess, high byte first. A match sets `won`: the display shows F, and each serial clock
shifts one bit of an 88-bit ROM out on `uio[4]`, MSB first.

```mermaid
flowchart LR
    HI["submit 1: seed_hi"] --> REG["shift_q 15:0"]
    LO["submit 2: seed_lo"] --> REG
    REG --> EQ{"== seed ?"}
    EQ -- yes --> WON["won<br/>display F"]
    WON --> ROM["C O C O - C A F E<br/>seed xor 0xA53C"]
    ROM -- "1 bit per serial clock" --> OUT["uio 4"]
    EQ -- no --> W["wrong"]
```

## 6. Display, animation and sound

```mermaid
flowchart LR
    ROOM["room"] --> SEL{"won ?"}
    SEL -- no --> DEC["display<br/>digit to segments"]
    SEL -- "yes: F" --> DEC
    DEC --> AN["anim"]
    AN --> SEG["uo_out"]
    AN --> BZ["buzzer"]
```

```mermaid
stateDiagram-v2
    [*] --> Door: reset, silent chase
    Idle --> Door: door pulse
    Idle --> Wrong: wrong pulse
    Door --> Idle: 6 steps, decimal point on
    Wrong --> Idle: 8 steps
```

| Mode | Segments | Buzzer (free counter bit, at 1 MHz) |
| --- | --- | --- |
| Door | one segment chases a to f once | bit 9, then 8, then 7: about 1, 2, 4 kHz, rising |
| Wrong | everything blinks twice | bit 11, about 245 Hz, first blink only |
| Room 7 lockout | only segment g, overrides everything | bit 9, about 1 kHz drone |
| Idle | room digit, decimal point after a door | silent |

One animation step is one wrap of the free counter's low 16 bits: 65,536 clocks, about 65 ms at 1 MHz. Tones are
free-counter bits wired straight to the pin, so there is no separate tone divider. Animations never block
input.

## 7. Where to read the code

| Part | File |
| --- | --- |
| Top level and wiring | `src/project.v` |
| Synchronizers | `src/submit_edge.v`, `src/serial_in.v` |
| Room counter | `src/room_ctrl.v` |
| Shift register and comparator | `src/shared_regs.v` |
| Constants | `src/consts.v` |
| Free counter | `src/free_counter.v` |
| Rooms | `src/rooms/room0.v` to `src/rooms/room9.v` |
| Display and animation | `src/display.v`, `src/anim.v` |
| Solver for every room | `test/test.py` (`solve_room0` and so on), `solver/` |
