#!/usr/bin/env python3
"""Room 7 (Server closet) helper: find an input the mixer maps to T7, from the public source.

The room loads a 32-bit input as four bytes x0..x3, then runs 16 steps of
    x[k+4] = (rotl8(x[k], ROT_T) + x[k+1]) ^ RC ^ (k // 4)
and folds the last four bytes to 16 bits, result = (x16 ^ x18, x17 ^ x19); the door opens when
the result equals T7 (src/rooms/room7.v, src/consts.v). A wrong try locks the room for 65,537
to 131,072 clocks, so brute force is out. The fold keeps only 16 of 32 bits, so many inputs work.

This script reads ROT_T, RC and T7 straight out of the Verilog source, writes the 16 steps as an
SMT-LIB problem and asks z3 (the binary in oss-cad-suite; no Python package needed).
If z3 is not installed (a plain CI runner) it falls back to inverting the steps by hand: each
step is undone by a subtraction and a rotation, so pick any x16 and x17, set x18 and x19 from
T7, and run the 16 steps backwards. See solve_by_inversion().

Usage:
    python3 solver/room7.py            # prints an input as 4 bytes, first byte first
Run from a shell where z3 is on PATH, or let it find the one in ~/.apio/packages/oss-cad-suite.
"""
import glob
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "src")
STEPS = 16


def constants():
    """(ROT_T, RC, T7) as written in the Verilog."""
    with open(os.path.join(SRC, "rooms", "room7.v")) as f:
        r7 = f.read()
    with open(os.path.join(SRC, "consts.v")) as f:
        cs = f.read()

    def grab(text, name):
        m = re.search(r"localparam\s*(?:\[[^\]]*\])?\s*%s\s*=\s*\d*'([hd])([0-9A-Fa-f_]+)" % name, text)
        if not m:
            raise ValueError("constant %s not found in the source" % name)
        return int(m.group(2).replace("_", ""), 16 if m.group(1) == "h" else 10)

    return grab(r7, "ROT_T"), grab(r7, "RC"), grab(cs, "T7")


def find_z3():
    z3 = shutil.which("z3")
    if z3:
        return z3
    for p in glob.glob(os.path.expanduser("~/.apio/packages/oss-cad-suite/bin/z3")):
        return p
    raise FileNotFoundError("z3 not found: put the oss-cad-suite bin directory on PATH")


def smt_problem():
    rot_t, rc, t7 = constants()
    lines = ["(set-logic QF_BV)", "(declare-const x (_ BitVec 32))"]
    for i, (hi, lo) in enumerate(((31, 24), (23, 16), (15, 8), (7, 0))):
        lines.append("(define-fun x%d () (_ BitVec 8) ((_ extract %d %d) x))" % (i, hi, lo))
    for k in range(STEPS):
        lines.append("(define-fun x%d () (_ BitVec 8) (bvxor (bvxor (bvadd ((_ rotate_left %d) x%d) x%d) (_ bv%d 8)) (_ bv%d 8)))"
                     % (k + 4, rot_t, k, k + 1, rc, k // 4))
    n = STEPS
    lines.append("(assert (= (concat (bvxor x%d x%d) (bvxor x%d x%d)) (_ bv%d 16)))" % (n, n + 2, n + 1, n + 3, t7))
    lines += ["(check-sat)", "(get-value (x))"]
    return "\n".join(lines) + "\n"


def solve_by_inversion(x16=0, x17=0):
    """An input x with mix(x) == T7, without any solver: choose x16 and x17 freely, set x18 and x19
    so the fold gives T7, and run the 16 steps backwards. Any x16, x17 works (2**16 answers)."""
    rot_t, rc, t7 = constants()
    x = [0] * (STEPS + 4)
    x[STEPS], x[STEPS + 1] = x16 & 0xFF, x17 & 0xFF
    x[STEPS + 2] = ((t7 >> 8) & 0xFF) ^ x[STEPS]
    x[STEPS + 3] = (t7 & 0xFF) ^ x[STEPS + 1]
    for k in range(STEPS - 1, -1, -1):
        v = ((x[k + 4] ^ rc ^ (k // 4)) - x[k + 1]) & 0xFF        # = rotl8(x[k], ROT_T)
        x[k] = ((v >> rot_t) | (v << (8 - rot_t))) & 0xFF         # rotate right
    return (x[0] << 24) | (x[1] << 16) | (x[2] << 8) | x[3]


def solve():
    """An input x (32-bit int) with mix(x) == T7: z3 if it is installed, else by inversion."""
    try:
        return solve_with_z3()
    except FileNotFoundError:
        return solve_by_inversion()


def solve_with_z3():
    """The same, asking the z3 binary (raises FileNotFoundError if there is none)."""
    out = subprocess.run([find_z3(), "-smt2", "-in"], input=smt_problem(), capture_output=True,
                         text=True, timeout=120).stdout
    if not out.startswith("sat"):
        raise RuntimeError("z3 found no input: %r" % out[:200])
    m = re.search(r"#x([0-9a-fA-F]{8})", out)
    return int(m.group(1), 16)


def to_bytes(x):
    return [(x >> s) & 0xFF for s in (24, 16, 8, 0)]


def main():
    x = solve()
    print("an input that opens the door: " + " ".join("0x%02X" % b for b in to_bytes(x)))
    print("submit these four bytes, first byte first, one submit each")
    return 0


if __name__ == "__main__":
    sys.exit(main())
