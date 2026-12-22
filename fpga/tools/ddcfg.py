"""DeadDialect FPGA register map and keyring -> register writes (sim and board)."""
CTRL, STATUS, FP, BIN_FP, FETCHES, CYCLES, ID, DELIVERED = (
    0x000, 0x004, 0x008, 0x00C, 0x010, 0x014, 0x018, 0x01C)
OPMAP, REGMAP = 0x200, 0x400
ID_VALUE = 0x44440001
RUN, REMAP_EN, FP_ACTIVE, STRICT = 1, 2, 4, 8
MAILBOX_MSG, MAILBOX_RESULT, MAILBOX_DONE = 0xFF00, 0xFFF0, 0xFFFC
DONE_SIGNATURE = 0x4B4F4444          # "DDOK"


def ctrl_value(sess, run, strict=True, window=8):
    return ((RUN if run else 0) | REMAP_EN | (FP_ACTIVE if sess["fp_active"] else 0)
            | (STRICT if strict else 0) | ((window & 0xF) << 4))


def keyring_writes(sess, strict=True, window=8):
    """Writes that hold the core, load a keyring, then release the core."""
    w = [(CTRL, ctrl_value(sess, False, strict, window)), (FP, sess["fp"])]
    w += [(OPMAP + 4 * i, v) for i, v in enumerate(sess["op_rev"])]
    w += [(REGMAP + 4 * i, v) for i, v in enumerate(sess["reg_rev"])]
    w.append((CTRL, ctrl_value(sess, True, strict, window)))
    return w


def decode_status(st):
    return {"trap": st & 1, "blocked": (st >> 1) & 1, "checked": (st >> 2) & 1,
            "bin_fp_valid": (st >> 3) & 1}
