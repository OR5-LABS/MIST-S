# Makefile -- top-level entry point for MIST-S workflows

.PHONY: formal cocotb rand-cosim coverage arch all sim debug regtag rvfi dhrystone coremark bench isa test clean help

all: sim

sim:
	./build.sh sim

debug:
	./build.sh debug

regtag:
	./build.sh regtag

rvfi:
	./build.sh rvfi

dhrystone:
	./build.sh dhrystone

coremark:
	./build.sh coremark

bench:
	$(MAKE) -C bench all

arch:
	$(MAKE) -C arch-test test

isa:
	./run_isa.sh

test:
	./run_tests.sh

clean:
	./build.sh clean
	$(MAKE) -C bench clean
	rm -rf sim/ build/isa/

help:
	@echo "MIST-S Build & Test Targets:"
	@echo "  make              compile RTL & run capability smoke test"
	@echo "  make debug        run JTAG / Debug Module testbench"
	@echo "  make regtag       run register-tag capability testbench"
	@echo "  make rvfi         run RVFI interface testbench"
	@echo "  make dhrystone    run Dhrystone 2.1 benchmark (via Verilator)"
	@echo "  make coremark     run CoreMark 1.0 benchmark (via Verilator)"
	@echo "  make bench        run full Verilator benchmark suite & report"
	@echo "  make arch         run the official RISC-V Architecture Test suite"
	@echo "  make isa          run official riscv-tests ISA suites (RV32IMAC)"
	@echo "  make test         run full regression check (expected.txt)"
	@echo "  make clean        clean simulation & benchmark artifacts"

formal:
	./formal/run_formal.sh

cocotb:
	mkdir -p sim
	$(MAKE) -C dv/cocotb VLT_VERSION=5.049

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	./tests/run_coverage.sh
