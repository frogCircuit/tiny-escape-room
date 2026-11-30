#!/usr/bin/env python3
"""Copy the bench scripts to a Raspberry Pi Pico running MicroPython, and run them there.

    python3 solver/pico_run.py --first 0 --last 9 [--port /dev/cu.usbmodemXXXX]
    python3 solver/pico_run.py --check        # upload and import only; touches no GPIO
    python3 solver/pico_run.py --wiretest     # wiring loopback test (load fpga/pico_wiretest first)
    python3 solver/pico_run.py --gamecheck    # wires checked through the real game (game bitstream)
    python3 solver/pico_run.py --show 1.0     # the whole game, pausing after each room to watch and listen
    python3 solver/pico_run.py --probe        # drives ui_in and the clock slowly: watch the board LEDs

Uses the MicroPython raw REPL over the serial port (standard library only; no mpremote).
It copies pico_bench.py, room6.py and room8.py to the Pico's flash root. It never touches
main.py. The run starts by interrupting whatever the Pico is running (Ctrl-C); that program
starts again at the next reset or power cycle.
"""
import argparse
import glob
import os
import select
import sys
import termios
import time

HERE = os.path.dirname(os.path.abspath(__file__))
FILES = ["pico_bench.py", "pico_wiretest.py", "room6.py", "room8.py"]


class Raw:
    def __init__(self, port):
        self.fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        a = termios.tcgetattr(self.fd)
        a[0] = a[1] = a[3] = 0
        a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
        a[4] = a[5] = termios.B115200
        termios.tcsetattr(self.fd, termios.TCSANOW, a)
        self.buf = b""

    def write(self, data):
        while data:
            select.select([], [self.fd], [], 1.0)
            try:
                n = os.write(self.fd, data)
            except BlockingIOError:
                continue
            data = data[n:]

    def read_until(self, marker, timeout=10.0, echo=False):
        """Return everything up to and including marker; bytes after it stay buffered."""
        end = time.time() + timeout
        while marker not in self.buf:
            if time.time() > end:
                raise TimeoutError(f"waiting for {marker!r}, got {self.buf[-200:]!r}")
            if select.select([self.fd], [], [], 0.05)[0]:
                try:
                    chunk = os.read(self.fd, 4096)
                except BlockingIOError:
                    continue
                self.buf += chunk
                if echo:
                    sys.stdout.write(chunk.decode("utf-8", "replace"))
                    sys.stdout.flush()
        k = self.buf.index(marker) + len(marker)
        out, self.buf = self.buf[:k], self.buf[k:]
        return out

    def enter_raw(self):
        self.write(b"\r\x03\x03")
        time.sleep(0.3)
        while select.select([self.fd], [], [], 0.2)[0]:
            os.read(self.fd, 4096)
        self.buf = b""
        self.write(b"\x01")                                   # Ctrl-A: raw REPL
        self.read_until(b"raw REPL; CTRL-B to exit\r\n>")

    def exec(self, code, timeout=10.0, echo=False):
        """Run code in the raw REPL; return (stdout, stderr)."""
        self.write(code.encode() + b"\x04")
        self.read_until(b"OK", timeout=timeout)
        out = self.read_until(b"\x04", timeout=timeout, echo=echo)[:-1]
        err = self.read_until(b"\x04", timeout=timeout)[:-1]
        self.read_until(b">", timeout=timeout)
        return out.decode("utf-8", "replace"), err.decode("utf-8", "replace")

    def put(self, name, data):
        self.exec(f"f = open({name!r}, 'wb')")
        for i in range(0, len(data), 200):
            self.exec(f"f.write({data[i:i + 200]!r})")
        self.exec("f.close()")

    def leave_raw(self):
        self.write(b"\x02")                                   # Ctrl-B: back to the friendly REPL


def find_port():
    ports = sorted(glob.glob("/dev/cu.usbmodem*"))
    ports = [p for p in ports if "buspirate" not in p]
    return ports[0] if len(ports) == 1 else None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    ap.add_argument("--port")
    ap.add_argument("--first", type=int, default=0)
    ap.add_argument("--last", type=int, default=9)
    ap.add_argument("--room7", help="room 7 input as hex; default: solved here with z3 (solver/room7.py)")
    ap.add_argument("--show", type=float, default=0,
                    help="watch and listen: after each room let the clock run free for this many seconds")
    ap.add_argument("--wait", type=int, default=0,
                    help="wait exactly this many clock cycles before room 0, to aim at a seed")
    ap.add_argument("--jitter", type=int, default=20000,
                    help="random wait of up to this many clock cycles before room 0 (0 = none)")
    ap.add_argument("--check", action="store_true", help="upload and import only")
    ap.add_argument("--wiretest", action="store_true", help="loopback wiring test (wiretest bitstream)")
    ap.add_argument("--gamecheck", action="store_true", help="check the game's own signals (game bitstream)")
    ap.add_argument("--probe", action="store_true", help="slow ui_in and clock pattern to watch on the LEDs")
    args = ap.parse_args()
    port = args.port or find_port()
    if not port:
        print("could not pick one Pico port; pass --port /dev/cu.usbmodemXXXX")
        return 2
    pico = Raw(port)
    pico.enter_raw()
    for name in FILES:
        with open(os.path.join(HERE, name), "rb") as f:
            pico.put(name, f.read())
        print("copied", name)
    drop = "import sys\nfor m in ('pico_bench', 'pico_wiretest', 'room6', 'room8'):\n    sys.modules.pop(m, None)\n"
    if args.check:
        out, err = pico.exec(drop + "import pico_bench\nprint('import ok')")
        print(out + err)
        pico.leave_raw()
        return 1 if err else 0
    room7_x = None
    if not (args.check or args.wiretest or args.gamecheck or args.probe) and args.first <= 7 <= args.last:
        if args.room7:
            room7_x = int(args.room7, 16)
        else:
            sys.path.insert(0, HERE)
            import room7 as solver7
            room7_x = solver7.solve()
        print("room 7 input 0x%08X" % room7_x)
    if args.wiretest:
        job, label = "import pico_wiretest\nok = pico_wiretest.run()", "the wiring loopback test"
    elif args.probe:
        job, label = "import pico_bench\nok = pico_bench.probe()", "the LED probe"
    elif args.gamecheck:
        job, label = "import pico_bench\nok = pico_bench.gamecheck()", "the game wire check"
    else:
        job = f"import pico_bench\nok = pico_bench.run({args.first}, {args.last}, jitter={args.jitter}, wait={args.wait}, show={args.show}, room7={room7_x})"
        label = f"rooms {args.first} to {args.last}"
    print(f"running {label} on the Pico\n")
    out, err = pico.exec(drop + job, timeout=600, echo=True)
    pico.leave_raw()
    if err:
        print("\nPico error:\n" + err)
        return 1
    return 0 if "PASS" in out else 1


if __name__ == "__main__":
    sys.exit(main())
