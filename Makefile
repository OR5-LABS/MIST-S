# Makefile -- top-level entry point for MIST-S workflows

.PHONY: all sim cap regtag debug rvfi random test clean help

all: sim

sim cap regtag debug rvfi random:
	./build.sh $@

test:
	./run_tests.sh

clean:
	./build.sh clean

help:
	@echo "MIST-S Build & Test Targets:"
	@echo "  make              smoke program"
	@echo "  make cap          capability rules, fault report, exceptions"
	@echo "  make regtag       pointer marks"
	@echo "  make debug        debug port"
	@echo "  make rvfi         RVFI trace"
	@echo "  make random       random programs against a model"
	@echo "  make test         all test scripts, compared with tests/expected.txt"
	@echo "  make clean        remove simulation and build files"
