import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, FallingEdge, with_timeout
from cocotb.utils import get_sim_time

ROOT = Path(__file__).resolve().parents[2]

sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "test" / "programmable_uart"))

from tools.assembler import assemble
from test_programmable_uart import reset, load_program, start_program


def find_engine(node):
    try:
        if hasattr(node, "regs") and hasattr(node, "pc"):
            return node
    except AttributeError:
        pass

    if hasattr(node, "__iter__"):
        for child in node:
            if hasattr(child, "_id"):
                result = find_engine(child)
                if result is not None:
                    return result

    return None


async def spi_slave(dut, response):

    received = 0
    bit_count = 0
    previous_clk = 0
    rising_edges = []
    falling_edges = []

    # Wait for active chip select
    while True:
        await FallingEdge(dut.clk)

        pins = int(dut.uio_out.value)
        oe = int(dut.uio_oe.value)

        if (oe & 8) and not (pins & 8):
            break

    # Present first MISO bit before first rising edge
    dut.uio_in.value = ((response >> 7) & 1) << 2

    for _ in range(10000):

        await FallingEdge(dut.clk)

        pins = int(dut.uio_out.value)

        sclk = pins & 1
        mosi = (pins >> 1) & 1
        cs = (pins >> 3) & 1

        if cs:
            break

        if sclk and not previous_clk:

            received = (received << 1) | mosi
            bit_count += 1

            rising_edges.append(
                float(get_sim_time(unit="ns"))
            )

        elif previous_clk and not sclk:

            falling_edges.append(
                float(get_sim_time(unit="ns"))
            )

            if bit_count < 8:
                next_bit = (
                    response >> (7 - bit_count)
                ) & 1

                dut.uio_in.value = next_bit << 2

        previous_clk = sclk

    assert bit_count == 8
    assert len(falling_edges) == 8

    for rise, fall in zip(rising_edges, falling_edges):
        high_time = fall - rise

        assert high_time == 5000, (
            f"Incorrect HIGH time: {high_time} ns"
        )

    for fall, rise in zip(falling_edges, rising_edges[1:]):
        low_time = rise - fall

        assert low_time == 5000, (
            f"Incorrect LOW time: {low_time} ns"
        )

    return received


@cocotb.test()
async def test_spi_full_duplex(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    template = (
        ROOT / "programs" / "spi_full_duplex_v2.asm"
    ).read_text()

    test_cases = [
        (0xB2, 0xA5),
        (0x55, 0xAA),
        (0xFF, 0x00),
        (0x00, 0xFF),
        (0x81, 0x42),
    ]

    for tx_byte, slave_byte in test_cases:

        await reset(dut)

        reversed_byte = int(
            f"{tx_byte:08b}"[::-1], 2
        )

        source = template.replace(
            "MOV R0, 0x4D",
            f"MOV R0, 0x{reversed_byte:02X}"
        )

        words = assemble(source)

        await load_program(dut, words)

        slave = cocotb.start_soon(
            spi_slave(dut, slave_byte)
        )

        await start_program(dut)

        slave_received = await with_timeout(
            slave, 1, "ms"
        )

        await Timer(1000, unit="ns")

        assert slave_received == tx_byte

        assert (int(dut.uo_out.value) & 1) == 0

        engine = find_engine(dut)

        assert engine is not None, (
            "Cannot locate protocol_engine hierarchy"
        )

        master_received = int(engine.regs[2].value)

        assert master_received == slave_byte, (
            f"Expected 0x{slave_byte:02X}, "
            f"received 0x{master_received:02X}"
        )

        dut._log.info(
            f"FULL DUPLEX PASSED: "
            f"Master TX=0x{tx_byte:02X}, "
            f"Master RX=0x{master_received:02X}"
        )
