/* 64 KiB block RAM at 0; mailbox at 0xFF00-0xFFFF (see mailbox.h). */
MEMORY { RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 0xFF00 }
ENTRY(_start)
SECTIONS {
  .text : { KEEP(*(.text.start)) *(.text .text.*) } > RAM
  .rodata : { *(.rodata .rodata.* .srodata .srodata.*) } > RAM
  .data : { *(.data .data.* .sdata .sdata.*) } > RAM
  .bss (NOLOAD) : { *(.bss .bss.* .sbss .sbss.* COMMON) } > RAM
}
