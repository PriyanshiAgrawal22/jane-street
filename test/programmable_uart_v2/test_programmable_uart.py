import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, ReadOnly, with_timeout

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.assembler import assemble

CLOCK_NS = 20
CLKS_PER_BIT = 5208
BIT_NS = CLOCK_NS * CLKS_PER_BIT


async def reset(dut):
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0

    await Timer(200, unit="ns")
    dut.rst_n.value = 1
    await Timer(200, unit="ns")


async def load_program(dut, words):
    assert len(words) <= 32

    dut.ui_in.value = 0b0100
    await Timer(300, unit="ns")

    for word in words:
        for bit_index in range(15, -1, -1):
            bit = (word >> bit_index) & 1

            dut.ui_in.value = 0b0100 | bit
            await Timer(500, unit="ns")

            dut.ui_in.value = 0b0110 | bit
            await Timer(500, unit="ns")

    dut.ui_in.value = 0b0100
    await Timer(300, unit="ns")

    dut.ui_in.value = 0
    await Timer(300, unit="ns")


async def start_program(dut):
    dut.ui_in.value = 0b1000
    await Timer(200, unit="ns")
    dut.ui_in.value = 0


def tx_value(dut):
    return int(dut.uio_out.value) & 1


async def receive_uart(dut):
    while True:
        await RisingEdge(dut.clk)
        await ReadOnly()

        enabled = int(dut.uio_oe.value) & 1

        if enabled and tx_value(dut) == 1:
            break

    while True:
        await RisingEdge(dut.clk)
        await ReadOnly()

        if tx_value(dut) == 0:
            break

    await Timer(BIT_NS // 2, unit="ns")
    assert tx_value(dut) == 0, "Invalid start bit"

    received = 0

    for index in range(8):
        await Timer(BIT_NS, unit="ns")

        bit = tx_value(dut)
        received |= bit << index

        dut._log.info(f"Data bit {index}: {bit}")

    await Timer(BIT_NS, unit="ns")
    assert tx_value(dut) == 1, "Invalid stop bit"

    return received


@cocotb.test()
async def test_programmable_uart(dut):

    cocotb.start_soon(
        Clock(dut.clk, CLOCK_NS, unit="ns").start()
    )

    template = (
        ROOT / "programs" / "uart_tx_v2.asm"
    ).read_text()

    test_bytes = [
        0xB2, 0x55, 0xA5, 0x00,
        0xFF, 0x01, 0x80
    ]

    for expected in test_bytes:

        await reset(dut)

        source = template.replace(
            "MOV R0, 0xB2",
            f"MOV R0, 0x{expected:02X}"
        )

        words = assemble(source)

        await load_program(dut, words)

        receiver = cocotb.start_soon(
            receive_uart(dut)
        )

        await start_program(dut)

        received = await with_timeout(
            receiver, 2, "ms"
        )

        assert received == expected, (
            f"Expected 0x{expected:02X}, "
            f"received 0x{received:02X}"
        )

        await Timer(BIT_NS, unit="ns")

        assert (int(dut.uo_out.value) & 1) == 0
        assert tx_value(dut) == 1

        dut._log.info(
            f"UART PASSED: TX=0x{expected:02X}, "
            f"RX=0x{received:02X}"
        )
