#!/usr/bin/env python3
"""Stage everything the board needs into one directory (on the host).

  python3 fpga/board/stage.py [--out fpga/build/board] [--seed-a N --seed-b N]
  scp -r fpga/build/board root@<zcu102>:dd
  ssh root@<zcu102> 'cd dd && python3 dd_scenarios.py'
"""
import argparse
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "fpga" / "tools"))
import ddscen  # noqa: E402

ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
ap.add_argument("--out", type=Path, default=ROOT / "fpga" / "build" / "board")
ap.add_argument("--seed-a", type=int, default=1001)
ap.add_argument("--seed-b", type=int, default=2002)
a = ap.parse_args()
sessions = ddscen.stage(ROOT / "fpga" / "fw" / "build", a.out, a.seed_a, a.seed_b)
for f in ("fpga/board/dd_run.py", "fpga/board/dd_scenarios.py",
          "fpga/tools/ddcfg.py", "fpga/tools/ddscen.py"):
    shutil.copy(ROOT / f, a.out)
(a.out / "stage.json").write_text(json.dumps({
    "seed_a": a.seed_a, "seed_b": a.seed_b,
    "fp_a": f"{sessions['A']['fp']:06X}", "fp_b": f"{sessions['B']['fp']:06X}"}))
print(f"staged {len(list(a.out.iterdir()))} files in {a.out}")
