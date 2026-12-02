OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS
{
  . = 0x00000400;
  .text : { *(.text.start) *(.text*) *(.rodata*) }
  .data : { *(.data*) *(.sdata*) }
  .bss :
  {
    __bss_start = .;
    *(.bss*) *(.sbss*) *(COMMON) *(.scommon)
    __bss_end = .;
  }
  . = ALIGN(16);
  _end = .;
  ASSERT(_end + 1024 <= 0x3FFC,
         "Dhrystone image/BSS leaves less than 1 KiB below mailbox")
}
