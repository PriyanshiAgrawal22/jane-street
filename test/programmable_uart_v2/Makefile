SIM ?= icarus
TOPLEVEL_LANG = verilog

SRC_DIR = $(CURDIR)/../../src

VERILOG_SOURCES = $(SRC_DIR)/project.v
VERILOG_SOURCES += $(SRC_DIR)/protocol_system.v
VERILOG_SOURCES += $(SRC_DIR)/program_loader.v
VERILOG_SOURCES += $(SRC_DIR)/protocol_engine.v
VERILOG_SOURCES += $(SRC_DIR)/timer.v
VERILOG_SOURCES += $(SRC_DIR)/gpio.v
VERILOG_SOURCES += $(CURDIR)/tb.v

COMPILE_ARGS += -g2012
COMPILE_ARGS += -I$(SRC_DIR)

TOPLEVEL = tb
COCOTB_TEST_MODULES = test_programmable_uart

COCOTB_PLUSARGS += -fst

include $(shell cocotb-config --makefiles)/Makefile.sim
