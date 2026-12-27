import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer

ROOT = Path(__file__).resolve().parents[2]

sys.path.insert(0, str(ROOT))

sys.path.insert(
    0, str(ROOT / "test" / "programmable_uart")
)

sys.path.insert(
    0, str(ROOT / "test" / "spi_full_duplex")
)

from tools.assembler import assemble

from test_programmable_uart import (
    reset,
    load_program,
    start_program
)

from test_spi_full_duplex import find_engine


async def execute(dut, source, gpio_input=0):

    await reset(dut)

    dut.uio_in.value = gpio_input

    words = assemble(source)

    await load_program(dut, words)

    await start_program(dut)

    await Timer(2000, unit="ns")

    assert (int(dut.uo_out.value) & 1) == 0, \
        "Engine failed to halt"

    engine = find_engine(dut)

    assert engine is not None, \
        "Protocol engine not found"

    return engine


def read_reg(engine, index):

    return int(engine.regs[index].value)


# ==========================================
# TEST 1: OUT_SHIFT
# ==========================================

@cocotb.test()
async def test_out_shift(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = """
        DIR GPIO0, 1
        MOV R0, 0xB3
        OUT_SHIFT R0, GPIO0
        HALT
    """

    engine = await execute(dut, source)

    assert read_reg(engine, 0) == 0x59

    assert (int(dut.uio_out.value) & 1) == 1

    assert (int(dut.uio_oe.value) & 1) == 1

    dut._log.info("OUT_SHIFT PASSED")


# ==========================================
# TEST 2: IN_SHIFT
# ==========================================

@cocotb.test()
async def test_in_shift(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = """
        DIR GPIO2, 0
        MOV R2, 0x52
        IN_SHIFT R2, GPIO2
        HALT
    """

    engine = await execute(
        dut,
        source,
        gpio_input=0x04
    )

    assert read_reg(engine, 2) == 0xA5

    dut._log.info("IN_SHIFT PASSED")


# ==========================================
# TEST 3: DEC_JNZ
# ==========================================

@cocotb.test()
async def test_dec_jnz(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = """
        MOV R0, 0
        MOV R1, 3
        MOV R2, 1

        LOOP:
            ADD R0, R2
            DEC_JNZ R1, LOOP

        HALT
    """

    engine = await execute(dut, source)

    assert read_reg(engine, 0) == 3

    assert read_reg(engine, 1) == 0

    dut._log.info("DEC_JNZ PASSED")


# ==========================================
# TEST 4: DIR_SHIFT
# ==========================================

@cocotb.test()
async def test_dir_shift(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = """
        SET GPIO0, 0
        MOV R0, 0x03
        DIR_SHIFT GPIO0, R0
        HALT
    """

    engine = await execute(dut, source)

    assert read_reg(engine, 0) == 0x01

    assert (int(dut.uio_oe.value) & 1) == 1

    assert (int(dut.uio_out.value) & 1) == 0

    dut._log.info("DIR_SHIFT PASSED")


# ==========================================
# TEST 5: SHIFT EDGE CASES
# ==========================================

@cocotb.test()
async def test_shift_edge_cases(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = """
        DIR GPIO0, 1

        MOV R0, 0x80
        OUT_SHIFT R0, GPIO0

        MOV R2, 0xFF
        IN_SHIFT R2, GPIO2

        MOV R3, 0x02
        DIR_SHIFT GPIO1, R3

        HALT
    """

    engine = await execute(
        dut,
        source,
        gpio_input=0
    )

    assert read_reg(engine, 0) == 0x40

    assert read_reg(engine, 2) == 0xFE

    assert read_reg(engine, 3) == 0x01

    assert (int(dut.uio_out.value) & 1) == 0

    assert (int(dut.uio_oe.value) & 2) == 0

    dut._log.info("SHIFT EDGE CASES PASSED")


# ==========================================
# TEST 6: DEC_JNZ WRAPAROUND
# ==========================================

@cocotb.test()
async def test_dec_wraparound(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = """
        MOV R1, 0

        DEC_JNZ R1, TARGET

        MOV R0, 0xAA
        HALT

        TARGET:
            MOV R0, 0x55
            HALT
    """

    engine = await execute(dut, source)

    assert read_reg(engine, 1) == 0xFF

    assert read_reg(engine, 0) == 0x55

    dut._log.info("DEC_JNZ WRAPAROUND PASSED")