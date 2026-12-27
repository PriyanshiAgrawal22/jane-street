import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge, ReadOnly, with_timeout
from cocotb.utils import get_sim_time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "test" / "programmable_uart"))

from tools.assembler import assemble
from test_programmable_uart import reset, load_program, start_program


async def receive_spi(dut):
    received = 0
    previous_clk = 0
    edges = []

    while True:
        await RisingEdge(dut.clk)
        await ReadOnly()

        pins = int(dut.uio_out.value)
        oe = int(dut.uio_oe.value)

        if (oe & 8) and not (pins & 8):
            break

    for cycle in range(10000):
        await RisingEdge(dut.clk)
        await ReadOnly()

        pins = int(dut.uio_out.value)

        sclk = pins & 1
        mosi = (pins >> 1) & 1
        cs = (pins >> 3) & 1

        if cs:
            break

        if sclk and not previous_clk:
            received = (received << 1) | mosi
            edges.append(float(get_sim_time(unit="ns")))

            dut._log.info(
                f"SPI bit {len(edges)}: {mosi}"
            )

        previous_clk = sclk

    assert len(edges) == 8, (
        f"Expected 8 clock pulses, got {len(edges)}"
    )

    periods = [
        b - a for a, b in zip(edges, edges[1:])
    ]

    for period in periods:
        dut._log.info(f"SPI period: {period} ns")

        assert abs(period - 10000) <= 200, (
            f"Unexpected SPI period: {period} ns"
        )

    return received


@cocotb.test()
async def test_programmable_spi(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    template = (
        ROOT / "programs" / "spi_master.asm"
    ).read_text()

    for expected in [0xB2, 0x55, 0xA5, 0x00, 0xFF]:

        await reset(dut)

        reversed_byte = int(
            f"{expected:08b}"[::-1], 2
        )

        source = template.replace(
            "MOV R0, 0x4D",
            f"MOV R0, 0x{reversed_byte:02X}"
        )

        words = assemble(source)

        await load_program(dut, words)

        receiver = cocotb.start_soon(
            receive_spi(dut)
        )

        await start_program(dut)

        received = await with_timeout(
            receiver, 1, "ms"
        )

        assert received == expected, (
            f"Expected 0x{expected:02X}, "
            f"received 0x{received:02X}"
        )

        await Timer(1000, unit="ns")

        assert (int(dut.uo_out.value) & 1) == 0

        dut._log.info(
            f"SPI PASSED: TX=0x{expected:02X}, "
            f"RX=0x{received:02X}"
        )
