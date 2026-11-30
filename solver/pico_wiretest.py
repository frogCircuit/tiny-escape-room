"""Pico wiring discovery: finds where every wire between the Pico and the Basys 3 really goes.

Load fpga/pico_wiretest (apio upload) on the Basys 3 instead of the game, then run this twice:

  1. SW15 UP   (walk mode): the FPGA drives its five output wires on its own, one at a time.
     The Pico listens on EVERY usable GPIO and reports which GPIO sees each FPGA output.
  2. SW15 DOWN (code mode): the Pico drives each GPIO in turn (high, then low) while every
     other GPIO is an input. The FPGA answers with a 5-bit code on its output wires (table in
     fpga/pico_wiretest/wiretest.v); decoded through the map from step 1 the code says which
     FPGA pin that GPIO reaches.

Nothing is assumed about the wiring: the report is "GPIO n goes to FPGA pin X", plus what the
game script expects there. GPIOs found to be connected to FPGA outputs are never driven.
Run with solver/pico_run.py --wiretest. The script picks the step by itself: if the inputs
move on their own, it is step 1.
"""
import time
from machine import Pin

try:
    from time import sleep_ms, ticks_ms, ticks_diff
except ImportError:                 # host simulation
    def sleep_ms(ms):
        pass

    def ticks_ms():
        return int(time.monotonic() * 1000)

    def ticks_diff(a, b):
        return a - b

import pico_bench as pb

MAPFILE = "outmap.txt"
SCAN = tuple(range(0, 23)) + (26, 27, 28)      # every GPIO a Pico exposes (GP23 to GP25 are not on the board)

# the FPGA output wires, in the order of the code bits, with the Pico GPIO the game script expects
OUTS = (("busy uio[3]", "JB4", pb.GP_BUSY), ("serial out uio[4]", "JB7", pb.GP_SEROUT),
        ("door uio[6]", "JB8", pb.GP_DOOR), ("wrong uio[7]", "JB9", pb.GP_WRONG),
        ("buzzer uio[5]", "XA1_P", pb.GP_BUZZER))

# the 13 FPGA input signals, in the order of wiretest.v: (name, FPGA pin, GPIO the script expects, CODE)
SIGNALS = (
    ("ui_in[0]", "JC1", pb.GP_UI_IN[0], 1), ("ui_in[1]", "JC2", pb.GP_UI_IN[1], 2),
    ("ui_in[2]", "JC3", pb.GP_UI_IN[2], 4), ("ui_in[3]", "JC4", pb.GP_UI_IN[3], 8),
    ("ui_in[4]", "JC7", pb.GP_UI_IN[4], 16), ("ui_in[5]", "JC8", pb.GP_UI_IN[5], 3),
    ("ui_in[6]", "JC9", pb.GP_UI_IN[6], 5), ("ui_in[7]", "JC10", pb.GP_UI_IN[7], 6),
    ("submit uio[0]", "JB1", pb.GP_UIO_IN[0], 7), ("serial data uio[1]", "JB2", pb.GP_UIO_IN[1], 9),
    ("serial clock uio[2]", "JB3", pb.GP_UIO_IN[2], 10), ("clk", "JB10", pb.GP_CLK, 11),
    ("rst_n", "XA4_N", pb.GP_RST_N, 12),
    # spare JXADC pins: only here to find a rst_n wire plugged into the wrong header pin
    ("spare", "XA2_P", -1, 13), ("spare", "XA3_P", -1, 14), ("spare", "XA4_P", -1, 15),
    ("spare", "XA1_N", -1, 16), ("spare", "XA2_N", -1, 17), ("spare", "XA3_N", -1, 18))


def listen(skip=(), pull=Pin.PULL_DOWN):
    """Make every scanned GPIO an input; return {gpio: Pin}. Walk mode pulls them down (they only
    read FPGA outputs). Code mode uses no pull, so an idle Pico pin never fights an FPGA pull-up."""
    return {g: Pin(g, Pin.IN, pull) for g in SCAN if g not in skip}


def high_set(pins):
    return [g for g, p in pins.items() if p.value()]


def walking(pins):
    """True if any input changes by itself within 1.7 s while the Pico drives nothing."""
    first = high_set(pins)
    t0 = ticks_ms()
    while ticks_diff(ticks_ms(), t0) < 1700:
        if high_set(pins) != first:
            return True
    return False


def outputs_stage():
    """Find which GPIO sees each FPGA output. Saves the map. Returns True if all five are seen once."""
    print("walk mode: listening on all %d GPIOs for the five FPGA output wires" % len(SCAN))
    pins = listen()
    t_start = ticks_ms()
    prev = 0
    while True:                                  # the sync marker: all outputs high at once
        n = len(high_set(pins))
        if n >= 2 and prev < 2:
            break
        prev = n
        if ticks_diff(ticks_ms(), t_start) > 4000:
            print("FAIL: no sync marker seen: no GPIO is connected to an FPGA output, or SW15 is down")
            return False
    t0 = ticks_ms()
    while ticks_diff(ticks_ms(), t0) < 80:
        pass
    marker = high_set(pins)
    phases = []
    for k in range(5):
        while ticks_diff(ticks_ms(), t0) < int((k + 1.5) * 167.8):
            pass
        phases.append(high_set(pins))
    ok = True
    omap = []
    for k, (name, pin, expect) in enumerate(OUTS):
        gs = phases[k]
        if len(gs) == 1:
            omap.append(gs[0])
            good = gs[0] == expect
            ok = ok and good
            print("%-4s FPGA %-18s %-6s -> Pico GP%-2d (the game script expects GP%d)" % (
                "ok" if good else "WARN", name, pin, gs[0], expect))
        elif not gs:
            omap.append(-1)
            ok = False
            print("FAIL FPGA %-18s %-6s -> no Pico GPIO saw it: that wire is open or not connected" % (name, pin))
        else:
            omap.append(gs[0])
            ok = False
            print("FAIL FPGA %-18s %-6s -> seen on several GPIOs %s: those pins are wired together" % (
                name, pin, ", ".join("GP%d" % g for g in gs)))
    extra = [g for g in marker if g not in omap]
    if extra:
        ok = False
        print("note: GPIOs that went high with the sync marker but in no single phase: %s" % ", ".join("GP%d" % g for g in extra))
    try:
        with open(MAPFILE, "w") as f:
            f.write(",".join(str(x) for x in omap))
    except OSError:
        pass
    return ok


def load_map():
    try:
        with open(MAPFILE) as f:
            return [int(x) for x in f.read().strip().split(",")]
    except (OSError, ValueError):
        return None


def code_of(pins, omap):
    c = 0
    for k in range(5):
        g = omap[k]
        if g >= 0 and pins[g].value():
            c |= 1 << k
    return c


def inputs_stage(omap):
    """Drive each GPIO in turn to the opposite of its idle level and decode which FPGA pin it reaches.

    Idle means what the game does: every Pico output low, except rst_n (GP26 in the pin table),
    which idles high. GPIOs found to be FPGA outputs are only read. No pull settings are used:
    in MicroPython `pull=None` means "leave as it was", so a pull-down set earlier would fight the
    FPGA's pull-up on a line that must idle high."""
    print("code mode: driving each GPIO in turn; output map (code bit -> GPIO): %s" % omap)
    if -1 in omap:
        print("WARN an FPGA output wire was not found in walk mode, so some results may be misleading")
    skip = [g for g in omap if g >= 0]

    def idle_level(g):
        return 1 if g == pb.GP_RST_N else 0

    reads = {g: Pin(g, Pin.IN, Pin.PULL_DOWN) for g in skip}
    drives = {g: Pin(g, Pin.OUT, value=idle_level(g)) for g in SCAN if g not in skip}
    pins = dict(reads)
    pins.update(drives)
    ok = True
    sleep_ms(2)
    c = code_of(pins, omap)
    if c:
        who = [x for x in SIGNALS if x[3] == c]
        if who:
            print("FAIL idle: FPGA pin %s (%s) reads active while every Pico pin is at its idle level (code %d)" % (
                who[0][1], who[0][0], c))
        else:
            print("FAIL idle: several FPGA pins read active at rest (code %d)" % c)
        print("     stopping: with an idle offset every later code would be misread")
        return False
    reach = {}                                   # FPGA signal index -> [gpio, ...]
    for g, pin in drives.items():
        idle = idle_level(g)
        pin.value(1 - idle)
        sleep_ms(2)
        code = code_of(pins, omap)
        pin.value(idle)
        if not code:
            continue                             # not connected to any FPGA input: stay quiet
        match = [i for i, s in enumerate(SIGNALS) if s[3] == code]
        if match:
            reach.setdefault(match[0], []).append(g)
        else:
            ok = False
            print("FAIL GP%-2d gave code %d: it reaches more than one FPGA pin (wires shorted together?)" % (g, code))
    print()
    for i, (name, pin, expect, _) in enumerate(SIGNALS):
        gs = reach.get(i, [])
        if name == "spare":
            if gs:
                ok = False
                print("FOUND Pico GP%-2d reaches %s, a spare JXADC pin. If that is your rst_n wire, move it to XA4_N"
                      " or tell me and I will move rst_n to %s" % (gs[0], pin, pin))
            continue
        if len(gs) == 1:
            good = gs[0] == expect
            ok = ok and good
            print("%-4s FPGA %-6s (%s) <- Pico GP%-2d (the game script expects GP%d)" % (
                "ok" if good else "WARN", pin, name, gs[0], expect))
        elif not gs:
            ok = False
            print("FAIL FPGA %-6s (%s): no Pico GPIO reaches it (wire open, or on another pin)" % (pin, name))
        else:
            ok = False
            print("FAIL FPGA %-6s (%s): reached by several GPIOs %s (wires shorted together)" % (
                pin, name, ", ".join("GP%d" % g for g in gs)))
    return ok


def run(pins=None):
    probe = listen()
    if walking(probe):
        ok = outputs_stage()
        print("outputs: all five wired as the script expects" if ok else
              "outputs: not as the script expects; this is where they really go")
        print("Now put SW15 down and run again for the inputs.")
        return ok
    omap = load_map()
    if omap is None:
        print("no output map saved: run once with SW15 up first")
        return False
    ok = inputs_stage(omap)
    print("PASS: every wire is where the game script expects it" if ok else
          "DONE: the lines above say where each wire really goes")
    return ok
