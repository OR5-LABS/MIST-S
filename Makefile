# Makefile -- top-level entry point for MIST-S workflows

.PHONY: formal all sim debug regtag rvfi test clean help

all: sim

sim:
	./build.sh sim

debug:
	./build.sh debug

regtag:
	./build.sh regtag

rvfi:
	./build.sh rvfi

test:
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf sim/

help:
	@echo "MIST-S Build & Test Targets:"
	@echo "  make              compile RTL & run capability smoke test"
	@echo "  make debug        run JTAG / Debug Module testbench"
	@echo "  make regtag       run register-tag capability testbench"
	@echo "  make rvfi         run RVFI interface testbench"
	@echo "  make test         run full regression check (expected.txt)"
	@echo "  make clean        clean simulation artifacts"

formal:
	./formal/run_formal.sh
