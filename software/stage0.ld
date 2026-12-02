OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
  . = 0x00000000;
  .text : { *(.text.start) *(.text*) *(.rodata*) }
  ASSERT(SIZEOF(.text) <= 0x400, "stage-0 exceeds its 1 KiB RAM slot")
  /DISCARD/ : { *(.comment*) *(.riscv.attributes*) }
}
