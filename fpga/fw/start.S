# DeadDialect bare-metal startup for PicoRV32 (RV32I, no RVC).
# .text+0 is the reset vector. Its first two words are placeholders that
# dd_rewrite.py overwrites with the session fingerprint NOPs; in a standard
# build they are harmless and are not fingerprint NOPs (rd = ra, not x0).
.section .text.start
.global _start
_start:
    addi    ra, ra, 0
    addi    ra, ra, 0
    li      sp, 0xFF00          # stack grows down below the mailbox
    call    main
    li      t0, 0xFFFC          # completion signature "DDOK"
    li      t1, 0x4B4F4444
    sw      t1, 0(t0)
1:  j       1b
