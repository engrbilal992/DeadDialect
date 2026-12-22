#!/usr/bin/env python3
"""Run the DeadDialect security scenarios on the ZCU102 (on the board, as root).

Run in the directory produced by `python3 fpga/board/stage.py` on the host,
after copying it to the board:   python3 dd_scenarios.py
"""
import json
from pathlib import Path

import dd_run
import ddscen

here = Path(__file__).resolve().parent
ctrl, ram = dd_run.open_board()
res = {}
for key, _, img, sess in ddscen.SCENARIOS:
    res[key] = dd_run.run(ctrl, ram, (here / f"{img}.bin").read_bytes(),
                          ddscen.load_session(here, sess))
ctrl.wr(0, 0)   # leave the core in reset
(here / "results.json").write_text(json.dumps(res, indent=1))
meta = json.loads((here / "stage.json").read_text())
good = ddscen.report(res, f"ZCU102: session A seed {meta['seed_a']} FP 0x{meta['fp_a']}, "
                          f"session B seed {meta['seed_b']} FP 0x{meta['fp_b']}")
raise SystemExit(0 if good else 1)
