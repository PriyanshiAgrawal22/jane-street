SIM ?= icarus

TOPLEVEL_LANG = verilog

SRC_DIR := $(abspath ../../src)
MODEL_DIR := $(abspath ../sram_model)

VERILOG_SOURCES = \
    $(MODEL_DIR)/RM_IHPSG13_1P_core_behavioral_bm_bist.v \
    $(MODEL_DIR)/RM_IHPSG13_1P_256x16_c2_bm_bist.v \
    $(SRC_DIR)/sram_bb.v \
    $(SRC_DIR)/instruction_memory.v \
    $(PWD)/tb_instruction_memory.v

COMPILE_ARGS += -g2012 -DSIM -DFUNCTIONAL

COCOTB_TOPLEVEL = tb_instruction_memory
COCOTB_TEST_MODULES = test_instruction_memory

include $(shell cocotb-config --makefiles)/Makefile.sim