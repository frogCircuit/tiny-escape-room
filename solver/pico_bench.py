"""Pico bench: plays the Tiny Escape Room from a Raspberry Pi Pico (MicroPython), through the
same pins the Tiny Tapeout demo board has: ui_in, uio, uo_out, clk and rst_n.

On the Basys 3 the Pico is wired to the wrapper's TT mode (docs/bench-pico.md). The room logic
below only talks to a `TTPins` object, so it does not know what is behind it. To run the same
script on the demo board with real silicon, write a TTPins class with the same methods on top of
the demo board's own API and pass it to run(). (Not written here: the demo board API has not been
checked.)

The Pico owns the design clock, so room 3's one-cycle race and room 4's busy-pin timing are
exact (it counts clock cycles, not microseconds). Each room is confirmed by the door pulse
(uio[6]), which the Pico samples after every clock it generates.

Run from the Mac with solver/pico_run.py, or on the Pico with `import pico_bench; pico_bench.run()`.
Needs room6.py and room8.py on the Pico too (pico_run.py copies them).
"""
from machine import Pin

import room6 as lfsr    # solver/room6.py: LFSR state recovery
import room8 as crc    # solver/room8.py: CRC helper (the room functions below keep the plain names)

# TT signal -> Pico GPIO (this wiring: docs/bench-pico.md). Only this table and TTPins are board specific.
GP_UI_IN = (0, 2, 4, 6, 1, 3, 5, 7)        # ui_in[0..7] -> JC1 JC2 JC3 JC4 JC7 JC8 JC9 JC10   Pico -> design
GP_UIO_IN = (8, 10, 12)                    # uio[0] submit, uio[1] serial data, uio[2] serial clock -> JB1 JB2 JB3
GP_BUSY, GP_SEROUT, GP_DOOR, GP_WRONG = 14, 9, 11, 13    # uio[3] JB4, uio[4] JB7, uio[6] JB8, uio[7] JB9   design -> Pico
GP_BUZZER = 15                             # uio[5]                                           design -> Pico
GP_CLK = 22                                # clk
GP_RST_N = 26                              # rst_n, active low

K0 = 0x3C
K1 = (0x11, 0x6E, 0xA4, 0xD9)
K2 = 0xB3A5
CMD_DUMP = 0xA5
C1 = 0x5C                   # room 4: password byte = (seed_hi ^ C1) + i * 0x11
FLAG = "COCO-CAFE"          # room 9
RUN_K = 0xA53C              # room 9: run code = seed ^ RUN_K


class TTPins:
    """The Tiny Tapeout pins as the Pico sees them."""

    def __init__(self):
        self._ui = [Pin(n, Pin.OUT, value=0) for n in GP_UI_IN]
        self._uio = [Pin(n, Pin.OUT, value=0) for n in GP_UIO_IN]
        self._clk = Pin(GP_CLK, Pin.OUT, value=0)
        self._rst_n = Pin(GP_RST_N, Pin.OUT, value=1)
        self._busy = Pin(GP_BUSY, Pin.IN, Pin.PULL_DOWN)
        self._serout = Pin(GP_SEROUT, Pin.IN, Pin.PULL_DOWN)
        self._door = Pin(GP_DOOR, Pin.IN, Pin.PULL_DOWN)
        self._wrong = Pin(GP_WRONG, Pin.IN, Pin.PULL_DOWN)
        self._buzzer = Pin(GP_BUZZER, Pin.IN, Pin.PULL_DOWN)

    def ui_in(self, v):
        for i, p in enumerate(self._ui):
            p.value((v >> i) & 1)

    def uio_in(self, bit, v):              # bit 0 submit, 1 serial data, 2 serial clock
        self._uio[bit].value(v)

    def clk(self, v):
        self._clk.value(v)

    def clock_free(self, hz=1000000):
        """Let the design clock run by itself (hardware PWM on the clock pin), so animations and
        buzzer tones come out at their real speed and pitch (1 MHz is the demo board rate)."""
        from machine import PWM
        self._pwm = PWM(Pin(GP_CLK), freq=hz, duty_u16=32768)

    def clock_step(self):
        """Back to stepping the clock one edge at a time."""
        self._pwm.deinit()
        self._clk = Pin(GP_CLK, Pin.OUT, value=0)

    def rst_n(self, v):
        self._rst_n.value(v)

    def busy(self):
        return self._busy.value()

    def serout(self):
        return self._serout.value()

    def door(self):
        return self._door.value()

    def wrong(self):
        return self._wrong.value()

    def buzzer(self):
        return self._buzzer.value()


class Bench:
    def __init__(self, pins):
        self.p = pins
        self.runs = []          # lengths of the busy runs seen, in design clock cycles
        self._run = 0
        self.leak = {}          # seed bytes learned on the way: 'hi' from room 4, 'lo' from room 6
        self.room7_input = None  # 32-bit input for room 7, solved on the Mac
        self.door_seen = False  # door pulse seen at some cycle since clear_flags()
        self.wrong_seen = False
        self.watch_buzzer = False   # count buzzer edges too (one more pin read per cycle)
        self.buzz_edges = 0
        self._bz = 0

    # ---- the clock: one cycle = rise, fall, then look at the outputs ----
    def cycle(self):
        p = self.p
        p.clk(1)
        p.clk(0)
        if p.busy():
            self._run += 1
        elif self._run:
            self.runs.append(self._run)
            self._run = 0
        if p.door():
            self.door_seen = True
        if p.wrong():
            self.wrong_seen = True
        if self.watch_buzzer:
            v = p.buzzer()
            if v != self._bz:
                self.buzz_edges += 1
                self._bz = v

    def cycles(self, n):
        for _ in range(n):
            self.cycle()

    def show(self, seconds):
        """Let the clock run free for a while so the display animates and the buzzer sounds."""
        try:
            from time import sleep_ms
        except ImportError:
            return
        self.p.clock_free()
        sleep_ms(int(seconds * 1000))
        self.p.clock_step()

    def clear_flags(self):
        self.door_seen = False
        self.wrong_seen = False

    # ---- the player's hands ----
    def press(self, code, hold=4, gap=4):
        """Put `code` on ui_in and press submit for `hold` cycles."""
        self.p.ui_in(code)
        self.p.uio_in(0, 1)
        self.cycles(hold)
        self.p.uio_in(0, 0)
        self.cycles(gap)

    def serial_bit(self, b, hold=3):
        """One serial clock pulse carrying bit b (data stable before the rising edge)."""
        self.p.uio_in(1, b)
        self.cycles(hold)
        self.p.uio_in(2, 1)
        self.cycles(hold)
        self.p.uio_in(2, 0)
        self.cycles(hold)

    def send_bits(self, value, nbits):
        for i in range(nbits - 1, -1, -1):
            self.serial_bit((value >> i) & 1)
        self.p.uio_in(1, 0)

    def read_bits(self, n):
        """Clock out n bits from uio[4], MSB first: sample, then pulse the serial clock."""
        v = 0
        for _ in range(n):
            v = (v << 1) | self.p.serout()
            self.serial_bit(0)
        return v

    def reset(self):
        self.p.rst_n(0)
        self.cycles(6)
        self.p.rst_n(1)
        self.cycles(6)
        self.runs = []
        self._run = 0


# ---- rooms ----

def room0(b):
    b.press(K0)


def room1(b):
    for c in K1:
        b.press(c)


def room2(b):
    b.send_bits(K2, 16)
    b.press(0x00)


def race(b, delay=3, small=0x05, big=0xF5):
    """Hold submit; pass the check with `small`, then switch to `big` after `delay` cycles."""
    b.p.ui_in(small)
    b.p.uio_in(0, 1)
    b.cycles(delay)
    b.p.ui_in(big)
    b.cycles(4)
    b.p.uio_in(0, 0)
    b.cycles(4)


def room3(b):
    """Find the one-cycle window the way a player would: try every delay until the door opens.
    A wrong delay is harmless (it only fires the wrong-code pulse)."""
    for delay in range(1, 9):
        b.clear_flags()
        race(b, delay=delay)
        b.cycles(4)
        if b.door_seen:
            print("  race window: submit held %d cycles before ui_in changes" % delay)
            return
    raise RuntimeError("no delay from 1 to 8 won the race")


def attempt(b, bs):
    """Enter four bytes (one submit each); return how long busy stayed high, in cycles."""
    b.runs = []
    for x in bs:
        b.press(x)
    b.cycles(70)                       # the longest possible busy run is 64 cycles
    if len(b.runs) != 1:
        raise RuntimeError("busy did not run exactly once: " + str(b.runs))
    return b.runs[0]


def room4(b):
    """Recover the password byte by byte from the busy pin only, as a player would."""
    known = []
    for k in range(4):
        for cand in range(256):
            b.clear_flags()
            n = attempt(b, known + [cand] + [0] * (3 - k))
            if b.door_seen:            # accepted: the whole password was right
                pw = known + [cand] + [0] * (3 - k)
                b.leak["hi"] = pw[0] ^ C1          # P[0] = seed_hi ^ C1
                print("  password", pw, "-> seed high byte 0x%02X" % b.leak["hi"])
                return
            if n >= 16 * (k + 2):      # byte k right: the compare loop got further
                known.append(cand)
                break
        else:
            raise RuntimeError("no candidate for byte %d" % k)
    raise RuntimeError("password recovered but the door never opened")


def room5(b):
    b.send_bits(CMD_DUMP, 8)
    dump = b.read_bits(16)
    print("  dump 0x%04X" % dump)
    b.send_bits(dump & 0xFF, 8)        # the second command comes from the dump


def room6(b):
    ks = []
    for _ in range(32):
        b.serial_bit(0)
        ks.append(b.p.serout())
    s0 = lfsr.recover_state(ks)
    lo = lfsr.seed_lo_from_load_state(s0)
    print("  LFSR state 0x%04X, seed_lo 0x%02X" % (s0, lo))
    b.leak["lo"] = lo
    b.press(0x00)                      # submit: the next 16 bits are the answer
    for bit in lfsr.answer_bits(s0, 32):
        b.serial_bit(bit)
    b.p.uio_in(1, 0)


def room7(b):
    """Four bytes, first byte first, from solver/room7.py (z3 runs on the Mac, not on the Pico)."""
    x = b.room7_input
    if x is None:
        raise RuntimeError("room 7 needs an input from solver/room7.py: use pico_run.py, or pass room7=")
    for shift in (24, 16, 8, 0):
        b.press((x >> shift) & 0xFF)
    b.cycles(12)                       # four rounds, the compare, then the pulses


def enter_message(b, m):
    for x in crc.to_bytes(m):
        b.press(x)
    b.cycles(40)                       # 32 cycles of CRC


def room8_(b):
    tags = []
    for m in (crc.M1, crc.M2, crc.M3):
        enter_message(b, m)
        t = b.read_bits(8)
        if t != crc.crc8(m):
            raise RuntimeError("tag 0x%02X does not match the reference CRC 0x%02X" % (t, crc.crc8(m)))
        tags.append(t)
    fm, ft = crc.forge(crc.M1, crc.M2, crc.M3, *tags)
    enter_message(b, fm)
    b.press(ft)


def room9(b):
    """Enter the whole seed from the two leaks (high byte, then low byte); read the flag and run code."""
    if "hi" not in b.leak or "lo" not in b.leak:
        raise RuntimeError("room 9 needs the seed bytes from rooms 4 and 6: start the run at room 0 (or at least 4)")
    seed = (b.leak["hi"] << 8) | b.leak["lo"]
    print("  seed 0x%04X" % seed)
    b.press(b.leak["hi"])
    b.press(b.leak["lo"])
    b.cycles(4)
    if not b.door_seen:
        return                          # run() reports the missing door
    v = b.read_bits(88)                 # 88 serial bits: 9 flag characters, then the 16-bit run code
    chars = "".join(chr((v >> (80 - 8 * i)) & 0xFF) for i in range(9))
    run = v & 0xFFFF
    print("  flag %s, run code 0x%04X" % (chars, run))
    if chars != FLAG:
        raise RuntimeError("flag is %r, expected %r" % (chars, FLAG))
    if run != (seed ^ RUN_K) & 0xFFFF:
        raise RuntimeError("run code 0x%04X, expected 0x%04X" % (run, (seed ^ RUN_K) & 0xFFFF))


ROOMS = (room0, room1, room2, room3, room4, room5, room6, room7, room8_, room9)


def run(first=0, last=9, pins=None, jitter=0, wait=0, show=0, room7=None):
    """Play rooms first..last. jitter > 0 waits a random 0..jitter clock cycles before the room 0
    press, like a human's timing, so every run gets a different seed. wait waits exactly that many
    cycles instead (to aim at a chosen seed: the seed is the free counter at the room 0 press).
    show > 0 is the watch-and-listen mode: after the reset, a deliberate wrong code, and every
    room, the clock runs free for `show` seconds so the animations and chimes play at real speed."""
    b = Bench(pins if pins is not None else TTPins())
    b.room7_input = room7
    if first == 0:
        b.reset()
        if wait:
            print("waiting exactly %d cycles before room 0" % wait)
            b.cycles(wait)
        elif jitter:
            import random
            n = random.randint(0, jitter)
            print("waiting %d cycles before room 0, so the seed differs from run to run" % n)
            b.cycles(n)
        if show:
            print("reset animation (silent chase)")
            b.show(show)
            print("a deliberate wrong code in room 0: blinks twice, short buzz")
            b.press(0x00)
            b.show(show)
    else:
        print("starting at room %d: the display must already show %d" % (first, first))
    for r in range(first, last + 1):
        print("room %d" % r)
        b.cycles(2)
        b.clear_flags()
        ROOMS[r](b)
        b.cycles(8)
        if not b.door_seen:
            print("FAIL: room %d: no door pulse" % r)
            return False
        print("  door opened (wrong pulse %s)" % ("seen" if b.wrong_seen else "quiet"))
        if show:
            print("  watch: the door animation and chime" + (", then F" if r == 9 else ""))
            b.show(show)
    print("PASS: rooms %d to %d opened" % (first, last))
    return True


def gamecheck(pins=None):
    """Check the wires that carry the game's own signals, using the real game bitstream:
    clock and reset, submit and ui_in (a wrong code), the wrong pulse, the buzzer, the door pulse.
    The loopback test (pico_wiretest.py) proves every wire one by one; this proves the game works
    through them. busy and serial out are exercised by the full run (rooms 4 to 8)."""
    b = Bench(pins if pins is not None else TTPins())
    good = True

    def report(name, ok, detail=""):
        nonlocal good
        good = good and ok
        print("  %-34s %s %s" % (name, "ok" if ok else "FAIL", detail))

    b.reset()
    b.cycles(30)
    report("idle: no pulses after reset", not (b.door_seen or b.wrong_seen or b.runs))
    b.clear_flags()
    b.watch_buzzer = True
    b.buzz_edges = 0
    b.press(0x00)                                  # a wrong code in room 0
    report("submit + ui_in: wrong pulse", b.wrong_seen)
    n = 0
    while b.buzz_edges < 6 and n < 100000:         # the wrong-code buzz starts at once
        b.cycles(1000)
        n += 1000
    report("buzzer toggles", b.buzz_edges >= 6, "(%d edges in about %d cycles)" % (b.buzz_edges, n))
    b.watch_buzzer = False
    b.clear_flags()
    b.press(K0)                                    # the right code
    b.cycles(8)
    report("door pulse (room 0 solved)", b.door_seen)
    print("PASS" if good else "FAIL: see above")
    return good


def probe(pins=None):
    """Look at the board while this runs: it shows which hop between the Pico and the design works.

    With SW7 up the wrapper puts ui_in on LED0 to LED7 and the design clock on LED15.
    Part 1 (about 12 s): ui_in = 0xA5, so LED0, LED2, LED5, LED7 on and the rest off; the clock
    pin toggles once a second, so LED15 should blink.
    Part 2 (3 s): ui_in = 0x5A, so LED1, LED3, LED4, LED6 on.
    """
    from time import sleep_ms
    p = pins if pins is not None else TTPins()
    p.rst_n(1)
    for i in range(3):
        p.uio_in(i, 0)
    p.ui_in(0xA5)
    print("part 1: ui_in = 0xA5 (LED0, LED2, LED5, LED7 on), clock toggling once a second (LED15 blinks)")
    for _ in range(12):
        p.clk(1)
        sleep_ms(500)
        p.clk(0)
        sleep_ms(500)
    p.ui_in(0x5A)
    print("part 2: ui_in = 0x5A (LED1, LED3, LED4, LED6 on)")
    sleep_ms(3000)
    p.ui_in(0)
    print("done")
    return True
