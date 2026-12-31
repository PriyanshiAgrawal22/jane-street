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

# V3 SRAM simulation models
COMPILE_ARGS += -DSIM -DFUNCTIONAL
VERILOG_SOURCES += $(CURDIR)/../sram_model/RM_IHPSG13_1P_core_behavioral_bm_bist.v
VERILOG_SOURCES += $(CURDIR)/../sram_model/RM_IHPSG13_1P_256x16_c2_bm_bist.v
ifneq ($(GATES),yes)
VERILOG_SOURCES += $(CURDIR)/../../src/instruction_memory.v
VERILOG_SOURCES += $(CURDIR)/../../src/data_memory.v
VERILOG_SOURCES += $(CURDIR)/../../src/memory_arbiter.v
VERILOG_SOURCES += $(CURDIR)/../../src/data_host.v
endif

include $(shell cocotb-config --makefiles)/Makefile.sim
