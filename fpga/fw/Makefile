# Build the RV32I demo firmware with the riscv-elf-toolchain podman image:
#   podman run --rm -v "$PWD":/w:Z -w /w/fpga/fw riscv-elf-toolchain make
# (or `make` directly if riscv64-unknown-elf-gcc is on PATH).
CROSS   ?= riscv64-unknown-elf-
CFLAGS  := -march=rv32i -mabi=ilp32 -O2 -ffreestanding -fno-builtin \
           -fno-tree-loop-distribute-patterns -nostdlib -Wall -Wextra
LDFLAGS := -T link.ld -nostdlib -Wl,--no-relax
PROGS   := hello malware
OUT     := build

all: $(PROGS:%=$(OUT)/%.bin)

$(OUT)/%.elf: start.S %.c mailbox.h link.ld | $(OUT)
	$(CROSS)gcc $(CFLAGS) $(LDFLAGS) -o $@ start.S $*.c

$(OUT)/%.bin: $(OUT)/%.elf
	$(CROSS)objcopy -O binary $< $@
	$(CROSS)objdump -d $< > $(OUT)/$*.lst

$(OUT):
	mkdir -p $@

clean:
	rm -rf $(OUT)
.PRECIOUS: $(OUT)/%.elf
.PHONY: all clean
