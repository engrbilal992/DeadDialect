"""DeadDialect security scenarios, shared by the simulation and the board runner.

stage() builds every image and keyring from the demo firmware; SCENARIOS names
the image and keyring of each test; evaluate() applies the same pass criteria
to simulation and board results. A result is a dict with string values:
done, blocked, trap, binfp_valid, binfp, fetches, delivered, result, msg.
"""
import json
from pathlib import Path

SCENARIOS = [
    ("T1", "standard binary, empty keyring", "hello", "empty"),
    ("T2", "session-A binary, keyring A", "hello_A", "A"),
    ("T3", "standard binary, keyring A", "hello", "A"),
    ("T4", "session-A binary, empty keyring", "hello_A", "empty"),
    ("T5", "session-B binary, keyring A", "hello_B", "A"),
    ("T6", "malware for A, keyring A", "malware_A", "A"),
    ("T7", "malware for A, keyring B (rotated)", "malware_A", "B"),
    ("T8", "session-A binary, A keyring w/ B registers", "hello_A", "A_regs_B"),
    ("T9", "standard binary, FP-only keyring, window 8", "hello", "fp_only_qemu"),
]

NOTES = """\
T1 runs; T2 runs with T1's message and result.
T3, T5, T7 are blocked: no word of the program reaches the core (delivered = 0).
T4 never completes: the opcode layer hides the fingerprint, so a machine with
   no keyring sees nonsense and traps.
T6 runs: malware compiled for the current session is not stopped.
T8 runs with T1's result: renaming registers consistently across a whole
   self-contained program preserves its meaning, so the register layer alone
   does not break such a program; the fingerprint and opcode layers do.
T9 is blocked after 7 words, as QEMU's 8-instruction window allows."""


def stage(fw_dir, out_dir, seed_a, seed_b):
    """Write images (*.bin) and keyrings (session_*.json) into out_dir."""
    import dd_rewrite  # host only: needs the DeadDialect tree
    fw, out = Path(fw_dir), Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    for prog in ("hello", "malware"):
        (out / f"{prog}.bin").write_bytes((fw / f"{prog}.bin").read_bytes())
        for tag, seed in (("A", seed_a), ("B", seed_b)):
            data, *_ = dd_rewrite.rewrite(fw / f"{prog}.elf", fw / f"{prog}.bin", seed)
            (out / f"{prog}_{tag}.bin").write_bytes(data)
    a, b = dd_rewrite.session(seed_a), dd_rewrite.session(seed_b)
    e = dd_rewrite.empty_session()
    sessions = {
        "A": a, "B": b, "empty": e,
        "A_regs_B": dict(a, reg_rev=b["reg_rev"]),
        "fp_only_qemu": dict(e, fp_active=True, fp=a["fp"], strict=False, window=8),
    }
    for name, s in sessions.items():
        (out / f"session_{name}.json").write_text(json.dumps(s))
    return sessions


def load_session(out_dir, name):
    return json.loads((Path(out_dir) / f"session_{name}.json").read_text())


def evaluate(res):
    ok = lambda k: res[k]["done"] == "1" and res[k]["blocked"] == "0"
    blocked = lambda k: (res[k]["blocked"] == "1" and res[k]["done"] == "0"
                         and res[k]["msg"] == "")
    return {
        "T1": ok("T1") and res["T1"]["msg"].startswith("DeadDialect FPGA"),
        "T2": ok("T2") and (res["T2"]["result"], res["T2"]["msg"])
              == (res["T1"]["result"], res["T1"]["msg"]),
        "T3": blocked("T3") and res["T3"]["delivered"] == "0",
        "T4": res["T4"]["done"] == "0" and res["T4"]["msg"] == "",
        "T5": blocked("T5") and res["T5"]["delivered"] == "0",
        "T6": ok("T6") and res["T6"]["msg"] == "MALWARE EXECUTED",
        "T7": blocked("T7") and res["T7"]["delivered"] == "0",
        "T8": ok("T8") and res["T8"]["result"] == res["T1"]["result"],
        "T9": blocked("T9") and res["T9"]["delivered"] == "7",
    }


def report(res, header=""):
    passed = evaluate(res)
    if header:
        print(header + "\n")
    for key, desc, *_ in SCENARIOS:
        r = res[key]
        state = ("blocked" if r["blocked"] == "1" else "ran" if r["done"] == "1"
                 else "trapped" if r["trap"] == "1" else "timeout")
        fp = r["binfp"] if r["binfp_valid"] == "1" else "-"
        print(f"{key} {desc:44} {state:8} delivered={r['delivered']:>5} binfp={fp:6} "
              f"result={r['result']} msg={r['msg']!r:46} {'PASS' if passed[key] else 'FAIL'}")
    print("\n" + NOTES)
    return all(passed.values())
