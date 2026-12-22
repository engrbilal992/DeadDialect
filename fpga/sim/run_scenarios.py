#!/usr/bin/env python3
"""Run the DeadDialect security scenarios on the FPGA RTL in Icarus Verilog.

Builds the testbench (iverilog-sim podman image, or iverilog/vvp on PATH with
--local), stages images and keyrings for sessions A and B (fpga/tools/ddscen.py),
runs each scenario and checks it. Run from anywhere after building the firmware
(fpga/fw/Makefile):   python3 fpga/sim/run_scenarios.py
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "fpga" / "tools"))
import ddcfg  # noqa: E402
import ddscen  # noqa: E402

OUT = ROOT / "fpga" / "sim" / "build"
SRCS = ["fpga/third_party/picorv32/picorv32.v", "fpga/rtl/dd_remap.sv",
        "fpga/rtl/dd_fp_guard.sv", "fpga/rtl/dd_ctrl_axil.sv",
        "fpga/rtl/dd_picorv32_soc.sv", "fpga/sim/tb_dd.sv"]


def tool(local, *cmd):
    if not local:
        cmd = ("podman", "run", "--rm", "-v", f"{ROOT}:/w:Z", "-w", "/w", "iverilog-sim", *cmd)
    return subprocess.run(cmd, cwd=ROOT, check=True, capture_output=True, text=True).stdout


def rel(p):
    return str(Path(p).relative_to(ROOT))


def simulate(local, name, image, sess):
    img, cfg = OUT / f"{name}.hex", OUT / f"{name}.cfg"
    d = Path(image).read_bytes()
    d += bytes(-len(d) % 4)
    img.write_text("".join(f"{int.from_bytes(d[i:i+4], 'little'):08x}\n" for i in range(0, len(d), 4)))
    writes = ddcfg.keyring_writes(sess, sess.get("strict", True), sess.get("window", 8))
    cfg.write_text("".join(f"{a:03x} {v:08x}\n" for a, v in writes))
    out = tool(local, "vvp", "-n", rel(OUT / "tb.vvp"), f"+img={rel(img)}", f"+cfg={rel(cfg)}")
    m = re.search(r"RESULT (.*?) msg=(.*)", out)
    if not m:
        sys.exit(f"{name}: no RESULT line\n{out}")
    res = dict(re.findall(r"(\w+)=(\S*)", m.group(1)))
    res["msg"] = m.group(2).rstrip()
    return res


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--local", action="store_true", help="use iverilog/vvp from PATH")
    ap.add_argument("--seed-a", type=int, default=1001)
    ap.add_argument("--seed-b", type=int, default=2002)
    a = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    tool(a.local, "iverilog", "-g2012", "-o", rel(OUT / "tb.vvp"), *SRCS)
    sessions = ddscen.stage(ROOT / "fpga" / "fw" / "build", OUT, a.seed_a, a.seed_b)
    res = {key: simulate(a.local, key, OUT / f"{img}.bin", sessions[sess])
           for key, _, img, sess in ddscen.SCENARIOS}
    (OUT / "results.json").write_text(json.dumps(res, indent=1))
    good = ddscen.report(res, f"simulation: session A seed {a.seed_a} FP 0x{sessions['A']['fp']:06X}, "
                              f"session B seed {a.seed_b} FP 0x{sessions['B']['fp']:06X}")
    sys.exit(0 if good else 1)


if __name__ == "__main__":
    main()
