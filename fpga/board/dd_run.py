#!/usr/bin/env python3
"""Run one program on the DeadDialect ZCU102 design under one keyring (on the board).

  python3 dd_run.py hello_A.bin session_A.json
  python3 dd_run.py hello.bin session_empty.json --no-strict --window 8

Holds the core in reset, clears and loads the 64 KiB program RAM, verifies it,
writes the keyring tables, releases the core, and waits for the completion
signature, a trap, or a blocked fingerprint. Needs root (/dev/mem).
"""
import argparse
import json
import mmap
import os
import time
from ctypes import c_uint32
from pathlib import Path

import ddcfg

RAM_BASE, RAM_BYTES = 0xA0000000, 0x10000
CTRL_BASE, CTRL_BYTES = 0xA0010000, 0x1000


class Mmio:
    def __init__(self, phys, size):
        fd = os.open("/dev/mem", os.O_RDWR | os.O_SYNC)
        try:
            self.m = mmap.mmap(fd, size, flags=mmap.MAP_SHARED,
                               prot=mmap.PROT_READ | mmap.PROT_WRITE, offset=phys)
        finally:
            os.close(fd)

    def rd(self, off):
        return c_uint32.from_buffer(self.m, off).value

    def wr(self, off, val):
        c_uint32.from_buffer(self.m, off).value = val & 0xFFFFFFFF


def open_board():
    ctrl, ram = Mmio(CTRL_BASE, CTRL_BYTES), Mmio(RAM_BASE, RAM_BYTES)
    ident = ctrl.rd(ddcfg.ID)
    if ident != ddcfg.ID_VALUE:
        raise SystemExit(f"DeadDialect ID 0x{ident:08X} at 0x{CTRL_BASE:08X}; "
                         "is the dd_zcu102 bitstream loaded?")
    return ctrl, ram


def run(ctrl, ram, image, sess, strict=None, window=None, timeout=2.0):
    strict = sess.get("strict", True) if strict is None else strict
    window = sess.get("window", 8) if window is None else window
    if len(image) > ddcfg.MAILBOX_MSG:
        raise SystemExit("image overlaps the mailbox at 0xFF00")
    ctrl.wr(ddcfg.CTRL, 0)                                    # hold the core in reset
    padded = image + bytes(RAM_BYTES - len(image))            # clear stale contents
    for off in range(0, RAM_BYTES, 4):
        ram.wr(off, int.from_bytes(padded[off:off + 4], "little"))
    for off in range(0, len(image), 4):
        if ram.rd(off) != int.from_bytes(padded[off:off + 4], "little"):
            raise SystemExit(f"program RAM readback failed at 0x{off:X}")
    for addr, val in ddcfg.keyring_writes(sess, strict, window):  # last write releases
        ctrl.wr(addr, val)
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        st = ddcfg.decode_status(ctrl.rd(ddcfg.STATUS))
        if ram.rd(ddcfg.MAILBOX_DONE) == ddcfg.DONE_SIGNATURE or st["trap"]:
            break
    time.sleep(0.001)
    st = ddcfg.decode_status(ctrl.rd(ddcfg.STATUS))
    msg = bytearray()
    for off in range(ddcfg.MAILBOX_MSG, ddcfg.MAILBOX_RESULT, 4):
        msg += ram.rd(off).to_bytes(4, "little")
    msg = msg.split(b"\0", 1)[0].decode(errors="replace")
    return {
        "done": str(int(ram.rd(ddcfg.MAILBOX_DONE) == ddcfg.DONE_SIGNATURE)),
        "trap": str(st["trap"]), "blocked": str(st["blocked"]),
        "checked": str(st["checked"]), "binfp_valid": str(st["bin_fp_valid"]),
        "binfp": f"{ctrl.rd(ddcfg.BIN_FP):06x}",
        "fetches": str(ctrl.rd(ddcfg.FETCHES)), "delivered": str(ctrl.rd(ddcfg.DELIVERED)),
        "cycles": str(ctrl.rd(ddcfg.CYCLES)),
        "result": f"{ram.rd(ddcfg.MAILBOX_RESULT):08x}", "msg": msg,
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("image", type=Path)
    ap.add_argument("keyring", type=Path)
    ap.add_argument("--no-strict", action="store_true",
                    help="QEMU behaviour: search the first --window instructions")
    ap.add_argument("--window", type=int, default=None)
    ap.add_argument("--timeout", type=float, default=2.0)
    a = ap.parse_args()
    ctrl, ram = open_board()
    r = run(ctrl, ram, a.image.read_bytes(), json.loads(a.keyring.read_text()),
            strict=False if a.no_strict else None, window=a.window, timeout=a.timeout)
    state = ("BLOCKED" if r["blocked"] == "1" else "RAN" if r["done"] == "1"
             else "TRAPPED" if r["trap"] == "1" else "TIMEOUT")
    print(f"{state}: message {r['msg']!r}, result 0x{r['result']}, "
          f"{r['delivered']}/{r['fetches']} fetched words delivered, {r['cycles']} cycles, "
          f"binary fingerprint {r['binfp'] if r['binfp_valid'] == '1' else 'none'}")
    raise SystemExit(0 if state == "RAN" else 1)


if __name__ == "__main__":
    main()
