SIM ?= icarus

TOPLEVEL_LANG = verilog

VERILOG_SOURCES = $(CURDIR)/../../src/protocol_engine.v
VERILOG_SOURCES += $(CURDIR)/tb_protocol_engine.v

TOPLEVEL = tb_protocol_engine

COCOTB_TEST_MODULES = test_protocol_engine

COMPILE_ARGS += -g2012
COMPILE_ARGS += -I$(CURDIR)/../../src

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
