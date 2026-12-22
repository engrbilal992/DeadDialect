#!/usr/bin/env python3
"""Rewrite an RV32 bare-metal image for a DeadDialect session and emit its keyring.

The permutations come from the same code the QEMU flow uses, so one seed gives
the same session on both:
  opcode   trigger-remapping/isa_compile.py   generate_mapping(seed)
  register integration/isa_integrate.py       make_reg_perm(seed), make_fingerprint(seed),
                                              rewrite_registers(...)
Order: registers and fingerprint on the standard image, then the opcode
permutation over all of .text (fingerprint NOPs included). dd_remap undoes them
in the reverse order.

Usage:
  dd_rewrite.py keyring --seed N -o session.json          # keyring only
  dd_rewrite.py rewrite prog.elf prog.bin --seed N -o prog.dd.bin [--keyring session.json]
  dd_rewrite.py empty -o empty.json                       # no session (identity)
--seed defaults to 256 random bits. --qemu-dir DIR also writes QEMU-format
keyrings (map, register_keyring) for the same session.
"""
import argparse
import importlib.util
import json
import secrets
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def _load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


opc = _load("dd_isa_compile", ROOT / "trigger-remapping" / "isa_compile.py")
reg = _load("dd_isa_integrate", ROOT / "integration" / "isa_integrate.py")


def session(seed):
    """Keyring for one seed: reverse tables as the hardware loads them."""
    op_map = opc.generate_mapping(seed)            # standard -> remapped
    reg_perm = reg.make_reg_perm(seed)             # standard -> remapped
    fp, _, _ = reg.make_fingerprint(seed)
    op_rev = list(range(128))
    for std, mapped in op_map.items():
        op_rev[mapped] = std
    reg_rev = list(range(32))
    for std, mapped in enumerate(reg_perm):
        reg_rev[mapped] = std
    return {"seed": str(seed), "fp": fp, "fp_active": True,
            "op_rev": op_rev, "reg_rev": reg_rev}


def empty_session():
    return {"seed": None, "fp": 0, "fp_active": False,
            "op_rev": list(range(128)), "reg_rev": list(range(32))}


def text_bounds(elf):
    """(start, end) virtual addresses of .text in an ELF32 little-endian file."""
    if elf[:4] != b"\x7fELF" or elf[4] != 1:
        sys.exit("expected an ELF32 file")
    shoff, = struct.unpack_from("<I", elf, 32)
    shentsize, shnum, shstrndx = struct.unpack_from("<HHH", elf, 46)
    stroff = struct.unpack_from("<I", elf, shoff + shstrndx * shentsize + 16)[0]
    for i in range(shnum):
        name, _, _, addr, _, size = struct.unpack_from("<IIIIII", elf, shoff + i * shentsize)
        end = elf.index(b"\0", stroff + name)
        if elf[stroff + name:end] == b".text":
            return addr, addr + size
    sys.exit("no .text section")


def rewrite(elf_path, bin_path, seed):
    """Apply one session to a raw image whose .text is linked at address 0."""
    start, end = text_bounds(Path(elf_path).read_bytes())
    data = bytearray(Path(bin_path).read_bytes())
    if start != 0 or end > len(data):
        sys.exit(f".text 0x{start:x}-0x{end:x} must start at 0 and lie inside the image")
    if struct.unpack_from("<2I", data, start) != (0x00008093, 0x00008093):
        sys.exit("the first two .text words must be the start.S fingerprint placeholders")
    n_reg, fp = reg.rewrite_registers(data, start, end, reg.make_reg_perm(seed), seed)
    op_map = opc.generate_mapping(seed)
    n_op = 0
    for i in range(start, end - 3, 4):
        w, = struct.unpack_from("<I", data, i)
        if (w & 3) == 3 and (w & 0x7F) in op_map:
            new = (w & ~0x7F) | op_map[w & 0x7F]
            if new != w:
                struct.pack_into("<I", data, i, new)
                n_op += 1
    return data, fp, n_reg, n_op


def write_qemu(sess, directory):
    d = Path(directory)
    d.mkdir(parents=True, exist_ok=True)
    (d / "map").write_text("".join(f"{m} {s}\n" for m, s in enumerate(sess["op_rev"]) if m != s))
    lines = [f"FP {sess['fp']:06X}\n"] if sess["fp_active"] else []
    lines += [f"{m} {s}\n" for m, s in enumerate(sess["reg_rev"]) if m != s]
    (d / "register_keyring").write_text("".join(lines))


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    k = sub.add_parser("keyring")
    r = sub.add_parser("rewrite")
    e = sub.add_parser("empty")
    r.add_argument("elf")
    r.add_argument("bin")
    for p in (k, r):
        p.add_argument("--seed", type=int, default=None)
    for p in (k, r, e):
        p.add_argument("-o", "--output", required=True)
        p.add_argument("--qemu-dir")
    r.add_argument("--keyring", help="also write the session keyring JSON here")
    a = ap.parse_args()

    if a.cmd == "empty":
        sess = empty_session()
        Path(a.output).write_text(json.dumps(sess, indent=1))
    else:
        seed = a.seed if a.seed is not None else int.from_bytes(secrets.token_bytes(32), "big")
        sess = session(seed)
        if a.cmd == "keyring":
            Path(a.output).write_text(json.dumps(sess, indent=1))
        else:
            data, fp, n_reg, n_op = rewrite(a.elf, a.bin, seed)
            Path(a.output).write_bytes(data)
            if a.keyring:
                Path(a.keyring).write_text(json.dumps(sess, indent=1))
            print(f"{a.output}: FP 0x{fp:06X}, {n_reg} words register-remapped, "
                  f"{n_op} opcode-remapped")
    if a.qemu_dir:
        write_qemu(sess, a.qemu_dir)


if __name__ == "__main__":
    main()
