/* link.ld — riscv-tests "p" environment layout for the MIST-S SoC.

   mist_s_soc is split-memory: instruction fetch comes only from IMEM at 0x0,
   and the data port can READ from IMEM but can only WRITE to DRAM at
   0x8000_0000. The official ISA tests write to their .data area (sw/sb/sh/amo
   cases store into tdat), so every writable section has to live in DRAM.

   .text  -> IMEM  (loaded into dut.imem by run_isa.sh)
   .data  -> DRAM  (loaded into dut.dram by run_isa.sh; holds .rodata too, so
                    one contiguous image covers everything the tests read/write)
   .bss   -> DRAM, NOLOAD (the testbench zeroes dram at time 0)

   Build with the default medlow code model so `la` uses absolute lui/addi and
   can reach 0x8000_0000 from text at 0x0 (medany's pc-relative auipc cannot
   span that distance). */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY {
  IMEM (rx) : ORIGIN = 0x00000000, LENGTH = 32K
  DRAM (rw) : ORIGIN = 0x80000000, LENGTH = 32K
}

SECTIONS {
  .text : {
    KEEP(*(.text.init))
    *(.text)
    *(.text.*)
    . = ALIGN(4);
  } > IMEM

  .data : {
    *(.rodata) *(.rodata.*)
    *(.srodata) *(.srodata.*)
    *(.data) *(.data.*)
    *(.sdata) *(.sdata.*)
    . = ALIGN(4);
  } > DRAM

  .bss (NOLOAD) : {
    *(.sbss) *(.sbss.*)
    *(.bss) *(.bss.*)
    *(COMMON)
    . = ALIGN(4);
  } > DRAM

  _end = .;

  /DISCARD/ : { *(.comment) *(.note.*) *(.riscv.attributes) }
}
