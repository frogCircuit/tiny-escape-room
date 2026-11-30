#!/usr/bin/env python3
"""Room 6 (Radio room) helper: recover the LFSR state from keystream bits.

The chip's LFSR is 16-bit Galois: shift right, and when the bit falling out is 1,
XOR 0xB400 into the register. The bit falling out is the keystream bit. Send zeros
as known plaintext: the bits that come back ARE the keystream.

Usage (after sending 32 zero bits right after entering room 6, reading uio[4] after
each clock):
    python3 solver/room6.py 0110...   (32 characters of 0/1, in the order received)
It prints the state, seed_lo, and the 16 bits to send after pressing submit.
Pure Python, no dependencies.
"""
import sys

MASK = 0xB400
C2 = 0x96


def step(s):
    """One LFSR step: returns (next_state, keystream_bit)."""
    b = s & 1
    s >>= 1
    if b:
        s ^= MASK
    return s, b


def keystream(s, n):
    """n keystream bits from state s; returns (bits, state_after)."""
    out = []
    for _ in range(n):
        s, b = step(s)
        out.append(b)
    return out, s


def period():
    s, n = 1, 0
    while True:
        s, _ = step(s)
        n += 1
        if s == 1:
            return n


def _bitlen(x):
    """int.bit_length(), which MicroPython does not have."""
    n = 0
    while x:
        x >>= 1
        n += 1
    return n


def recover_state(bits):
    """Solve the starting state from keystream bits with GF(2) elimination.

    Each state bit is tracked as a 16-bit mask of which starting bits it depends on;
    every keystream bit gives one linear equation. Raises ValueError if the bits are
    not consistent with any single state or do not pin it down.
    """
    sym = [1 << i for i in range(16)]           # sym[i]: dependence of state bit i
    rows = []                                    # (mask, value)
    for b in bits:
        rows.append((sym[0], b))
        lsb = sym[0]
        sym = sym[1:] + [0]
        for j in range(16):
            if (MASK >> j) & 1:
                sym[j] ^= lsb
    # Gaussian elimination over GF(2)
    pivots = {}
    for mask, val in rows:
        for col, (pm, pv) in pivots.items():
            if (mask >> col) & 1:
                mask ^= pm
                val ^= pv
        if mask == 0:
            if val:
                raise ValueError("keystream is inconsistent with this LFSR")
            continue
        col = _bitlen(mask) - 1
        for c2, (pm, pv) in list(pivots.items()):
            if (pm >> col) & 1:
                pivots[c2] = (pm ^ mask, pv ^ val)
        pivots[col] = (mask, val)
    if len(pivots) < 16:
        raise ValueError("not enough keystream bits to pin down the state")
    s = 0
    for col, (pm, pv) in pivots.items():
        if pv:
            s |= 1 << col
    if keystream(s, len(bits))[0] != list(bits):
        raise ValueError("recovered state does not reproduce the keystream")
    return s


def seed_lo_from_load_state(s):
    """The room loads {seed_lo ^ C2, seed_lo}; returns seed_lo or raises."""
    lo = s & 0xFF
    if (s >> 8) != (lo ^ C2):
        raise ValueError("this is not a freshly loaded state (bits were sent before?)")
    return lo


def answer_bits(state, consumed, n=16):
    """The n keystream bits after `consumed` steps from `state`."""
    _, s = keystream(state, consumed)
    return keystream(s, n)[0]


def main(argv):
    if len(argv) != 2 or set(argv[1]) - {"0", "1"}:
        print(__doc__)
        return 2
    bits = [int(c) for c in argv[1]]
    s0 = recover_state(bits)
    print(f"state when you started: 0x{s0:04X}")
    try:
        print(f"seed_lo (for room 9):  0x{seed_lo_from_load_state(s0):02X}")
    except ValueError as e:
        print(f"seed_lo: {e}")
    ans = answer_bits(s0, len(bits))
    print("press submit, then send these 16 bits:", " ".join(str(b) for b in ans))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
