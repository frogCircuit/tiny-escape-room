#!/usr/bin/env python3
"""Room 7 (Server closet) helper: find an input the mixer maps to T7, from the public source.

The room runs a 32-bit input through four add-rotate-xor rounds and folds the result to 16 bits
(src/rooms/room7.v); the door opens when the result equals T7 (src/consts.v). A wrong try locks
the room for about 65,000 cycles, so brute force is out. The fold keeps only 16 of 32 bits, so
many inputs work; a bit-vector solver finds one in a moment.

This script reads ROT_B, ROT_A, RC and T7 straight out of the Verilog source, writes the four
rounds as an SMT-LIB problem and asks z3 (the binary in oss-cad-suite; no Python package needed).
If z3 is not installed (a plain CI runner) it falls back to inverting the rounds by hand:
add, rotate and xor all undo exactly, so pick any value for the final A, set B = T7 ^ A, and
run the four rounds backwards. See solve_by_inversion().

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
ROUNDS = 4


def constants():
    """(ROT_B, ROT_A, RC, T7) as written in the Verilog."""
    with open(os.path.join(SRC, "rooms", "room7.v")) as f:
        r7 = f.read()
    with open(os.path.join(SRC, "consts.v")) as f:
        cs = f.read()

    def grab(text, name):
        m = re.search(r"localparam\s*(?:\[[^\]]*\])?\s*%s\s*=\s*\d*'([hd])([0-9A-Fa-f_]+)" % name, text)
        if not m:
            raise ValueError("constant %s not found in the source" % name)
        return int(m.group(2).replace("_", ""), 16 if m.group(1) == "h" else 10)

    return grab(r7, "ROT_B"), grab(r7, "ROT_A"), grab(r7, "RC"), grab(cs, "T7")


def find_z3():
    z3 = shutil.which("z3")
    if z3:
        return z3
    for p in glob.glob(os.path.expanduser("~/.apio/packages/oss-cad-suite/bin/z3")):
        return p
    raise FileNotFoundError("z3 not found: put the oss-cad-suite bin directory on PATH")


def smt_problem():
    rot_b, rot_a, rc, t7 = constants()
    lines = ["(set-logic QF_BV)", "(declare-const x (_ BitVec 32))",
             "(define-fun a0 () (_ BitVec 16) ((_ extract 31 16) x))",
             "(define-fun b0 () (_ BitVec 16) ((_ extract 15 0) x))"]
    for n in range(ROUNDS):
        a, b = "a%d" % n, "b%d" % n
        lines.append("(define-fun a%d () (_ BitVec 16) (bvadd %s ((_ rotate_left %d) %s)))" % (n + 1, a, rot_b, b))
        lines.append("(define-fun b%d () (_ BitVec 16) (bvxor (bvxor %s ((_ rotate_left %d) a%d)) "
                     "(bvxor (_ bv%d 16) (_ bv%d 16))))" % (n + 1, b, rot_a, n + 1, rc, n))
    lines.append("(assert (= (bvxor a%d b%d) (_ bv%d 16)))" % (ROUNDS, ROUNDS, t7))
    lines += ["(check-sat)", "(get-value (x))"]
    return "\n".join(lines) + "\n"


def solve_by_inversion(a_final=0):
    """An input x with mix(x) == T7, without any solver: run the rounds backwards from
    (A, B) = (a_final, T7 ^ a_final). Any a_final works, which is why there are 2**16 answers."""
    rot_b, rot_a, rc, t7 = constants()
    mask = 0xFFFF

    def rotl(v, k):
        return ((v << k) | (v >> (16 - k))) & mask

    a, b = a_final & mask, (t7 ^ a_final) & mask
    for n in (3, 2, 1, 0):
        b = b ^ rotl(a, rot_a) ^ (rc ^ n)
        a = (a - rotl(b, rot_b)) & mask
    return (a << 16) | b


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
