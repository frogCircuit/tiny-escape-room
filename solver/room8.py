#!/usr/bin/env python3
"""Room 8 (Archive) helper: forge a CRC tag for a message starting with 0xAD.

A CRC with a fixed init is affine: for equal-length messages,
    crc(m1 ^ m2 ^ m3) == crc(m1) ^ crc(m2) ^ crc(m3).
The chip gives tags for messages that do not start with 0xAD, so ask for three whose
XOR starts with 0xAD, then submit the XOR with the XOR of the tags. You never need the
init constant.

Usage:
    python3 solver/room8.py                  # prints the three messages to request
    python3 solver/room8.py T1 T2 T3         # their tags (hex), prints what to submit
Pure Python, no dependencies.
"""
import sys

POLY = 0x07
INIT = 0x5B          # what the chip uses; only needed to check the forgery, not to do it

M1 = 0x01020304
M2 = 0x10203040
TARGET = 0xAD5EC0DE  # any message that starts with 0xAD
M3 = TARGET ^ M1 ^ M2


def to_bytes(m):
    return [(m >> s) & 0xFF for s in (24, 16, 8, 0)]


def crc8(m, init=INIT):
    """CRC-8, poly 0x07, MSB first, no final XOR, over a 32-bit message."""
    crc = init
    for byte in to_bytes(m):
        for i in range(7, -1, -1):
            fb = ((crc >> 7) & 1) ^ ((byte >> i) & 1)
            crc = ((crc << 1) & 0xFF) ^ (POLY if fb else 0)
    return crc


def forge(m1, m2, m3, t1, t2, t3):
    return m1 ^ m2 ^ m3, t1 ^ t2 ^ t3


def fmt(m):
    return " ".join(f"0x{b:02X}" for b in to_bytes(m))


def main(argv):
    for m in (M1, M2, M3):
        assert to_bytes(m)[0] != 0xAD
    if len(argv) == 1:
        print("Request the tag of each message (4 bytes, first byte first):")
        for i, m in enumerate((M1, M2, M3), start=1):
            print(f"  m{i}: {fmt(m)}")
        print("then run: python3 solver/room8.py T1 T2 T3")
        return 0
    if len(argv) != 4:
        print(__doc__)
        return 2
    t1, t2, t3 = (int(a, 16) for a in argv[1:])
    m, t = forge(M1, M2, M3, t1, t2, t3)
    print(f"submit the message {fmt(m)}, then the tag 0x{t:02X}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
