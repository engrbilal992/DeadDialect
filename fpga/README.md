# DeadDialect on the ZCU102 (FPGA)

Hardware version of the DeadDialect session dialect: a soft RISC-V core whose
instruction fetches pass through an un-permuter and a fingerprint guard. The
keyring lives in PL registers that the Zynq PS writes at session start, so a
session rotation is a register write, not a reboot of the FPGA.

```
 PS (Linux, dd_run.py) ──AXI──► program RAM (64 KiB, 0xA0000000) ◄── PicoRV32 data
                     └─AXI-Lite─► dd_ctrl_axil (0xA0010000): keyring, run, status
                                       │ tables
  fetch data ──► dd_remap (opcode⁻¹ then register⁻¹) ──► core decoder
                 dd_fp_guard (fingerprint pair at the reset vector)
                 └─ blocked: fetched word replaced by 0x00000000 → illegal-instruction trap
```

| Layer | QEMU (`integration/`, `trigger-remapping/`) | FPGA |
|---|---|---|
| Opcode, 12 primary opcodes | `isa_decode_instruction()` | `dd_remap`, 128×7 table |
| Register, 21 registers | `register_decode_instruction()` | `dd_remap`, 32×5 table, same `OPCODE_FIELDS` |
| Fingerprint, 24 bit | first 8 instructions, `SIGILL` | `dd_fp_guard`; strict mode (default) blocks before any unfingerprinted word reaches the core, QEMU mode searches 8 |
| Syscall | `do_syscall()` | not implemented: bare metal has no kernel |

`dd_rewrite.py` calls the existing `generate_mapping`, `make_reg_perm`,
`make_fingerprint` and `rewrite_registers`, so one seed gives the same
session in QEMU (`--qemu-dir` writes `map` and `register_keyring`) and on the
FPGA (`session.json`). The rewrite applies registers and the fingerprint first
and the opcode permutation second, including to the fingerprint words;
`dd_remap` undoes them in the reverse order.

## Layout

| Path | Contents |
|---|---|
| `rtl/dd_remap.sv`, `rtl/dd_fp_guard.sv`, `rtl/dd_ctrl_axil.sv` | Core-independent DeadDialect logic |
| `rtl/dd_picorv32_soc.sv` | PicoRV32 adapter: filter on fetch read data (`mem_instr`); core unmodified |
| `rtl/dd_zcu102_top.sv`, `vivado/` | ZCU102 block design and top level; PS settings copied from RISCV_SW_CTR |
| `fw/` | RV32I bare-metal demo programs (`hello`, `malware`) |
| `tools/dd_rewrite.py` | Session keyring and image rewriter |
| `tools/ddcfg.py`, `tools/ddscen.py` | Register map; scenarios shared by simulation and board |
| `sim/` | Icarus Verilog testbench and scenario runner |
| `board/` | Loader and scenario runner for the board, and the host stager |
| `third_party/picorv32` | Upstream PicoRV32 (git submodule) |

## Build and run

```bash
git submodule update --init fpga/third_party/picorv32

# Firmware (riscv-elf-toolchain podman image, or riscv64-unknown-elf-gcc on PATH)
podman run --rm -v "$PWD":/w:Z -w /w/fpga/fw riscv-elf-toolchain make

# Simulation of all scenarios (iverilog-sim podman image, or --local)
python3 fpga/sim/run_scenarios.py

# Bitstream and XSA (Vivado 2024.2), about 15 minutes
vivado -mode batch -source fpga/vivado/build.tcl -tclargs fpga/build
```

Load `fpga/build/dd_zcu102.bit` over JTAG while the existing PetaLinux keeps
running (the PS configuration matches RISCV_SW_CTR's boot image), then stage
and run the scenarios on the board:

```bash
xsct% connect; targets -set -filter {name =~ "PL"}; fpga -file fpga/build/dd_zcu102.bit
python3 fpga/board/stage.py
scp -r fpga/build/board root@msuzcu:dd
ssh root@msuzcu 'cd dd && python3 dd_scenarios.py'
```

One program under one keyring: `python3 dd_run.py hello_A.bin session_A.json`.

## Scenarios

| | Program | Keyring | Expected |
|---|---|---|---|
| T1 | standard | empty | runs |
| T2 | session A | A | runs, same output as T1 |
| T3 | standard | A | blocked, 0 words reach the core |
| T4 | session A | empty | never completes (the standard machine sees nonsense) |
| T5 | session B | A | blocked, 0 words |
| T6 | malware compiled for A | A | runs: same-session code is not stopped |
| T7 | malware compiled for A | B (rotated) | blocked, 0 words |
| T8 | session A | A with B's register table | runs, same output as T1 |
| T9 | standard | fingerprint only, QEMU window 8 | blocked after 7 words |

T8 shows a property of the register layer: renaming registers consistently
across a whole self-contained program preserves what it computes, so the
register permutation alone does not stop such a program. The fingerprint and
the opcode layer do. The register layer matters when code from two dialects
meets, for example injected code inside a session program.

## Moving to CVA6

`dd_remap`, `dd_fp_guard` and `dd_ctrl_axil` do not depend on PicoRV32. A CVA6
adapter applies `dd_remap` to the fetch data in the frontend before
`instr_realign`/decode, and feeds `dd_fp_guard` from retired instructions
rather than fetches, because CVA6 fetches speculatively. CVA6 must be built
without the C extension until the rewriter handles RVC, as in the QEMU flow
(`-march=rv64g`). Linux on CVA6 would also bring back the syscall layer.
