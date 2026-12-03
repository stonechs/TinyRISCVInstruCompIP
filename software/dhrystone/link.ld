OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
  . = 0;
  .text : { *(.text.start) *(.text*) *(.rodata*) }
  .data : { *(.data*) *(.sdata*) }
  . = ALIGN(4);
  .bss : {
    __bss_start = .;
    *(.bss*) *(.sbss*) *(COMMON) *(.scommon)
    . = ALIGN(4);
    __bss_end = .;
  }
  . = ALIGN(16);
  _end = .;
  ASSERT(_end + 1024 <= 0x3F00, "Dhrystone leaves less than 1 KiB for stack")
}
