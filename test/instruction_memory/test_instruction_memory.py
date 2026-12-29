import cocotb

from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer

CLOCK_NS = 20


async def reset(dut):

    dut.rst_n.value = 0
    dut.wr_req.value = 0
    dut.wr_addr.value = 0
    dut.wr_data.value = 0
    dut.rd_req.value = 0
    dut.rd_addr.value = 0

    for _ in range(5):
        await RisingEdge(dut.clk)

    await FallingEdge(dut.clk)

    dut.rst_n.value = 1


async def write_word(dut, address, data):

    await FallingEdge(dut.clk)

    dut.rd_req.value = 0
    dut.wr_req.value = 1

    dut.wr_addr.value = address
    dut.wr_data.value = data

    await RisingEdge(dut.clk)
    await Timer(9, unit="ns")

    assert int(dut.rd_valid.value) == 0

    await FallingEdge(dut.clk)

    dut.wr_req.value = 0


async def read_word(dut, address):

    await FallingEdge(dut.clk)

    dut.wr_req.value = 0
    dut.rd_req.value = 1
    dut.rd_addr.value = address

    await RisingEdge(dut.clk)
    await Timer(9, unit="ns")

    assert int(dut.rd_valid.value) == 1

    value = int(dut.rd_data.value)

    await FallingEdge(dut.clk)

    dut.rd_req.value = 0

    return value


@cocotb.test()
async def test_all_addresses(dut):

    cocotb.start_soon(
        Clock(dut.clk, CLOCK_NS, unit="ns").start()
    )

    await reset(dut)

    expected = {}

    for address in range(256):

        data = (address * 257) ^ 0xA5A5

        expected[address] = data

        await write_word(dut, address, data)

    for address in range(256):

        received = await read_word(dut, address)

        assert received == expected[address], (
            f"Address {address}: "
            f"Expected {expected[address]:04X}, "
            f"Received {received:04X}"
        )

    dut._log.info("All 256 SRAM addresses passed")


@cocotb.test()
async def test_boundary_addresses(dut):

    cocotb.start_soon(
        Clock(dut.clk, CLOCK_NS, unit="ns").start()
    )

    await reset(dut)

    addresses = [0, 31, 32, 127, 128, 255]

    for address in addresses:

        await write_word(
            dut, address, 0x1000 + address
        )

    for address in addresses:

        received = await read_word(dut, address)

        assert received == 0x1000 + address

    dut._log.info("Boundary address test passed")


@cocotb.test()
async def test_overwrite(dut):

    cocotb.start_soon(
        Clock(dut.clk, CLOCK_NS, unit="ns").start()
    )

    await reset(dut)

    await write_word(dut, 100, 0xAAAA)

    assert await read_word(dut, 100) == 0xAAAA

    await write_word(dut, 100, 0x5555)

    assert await read_word(dut, 100) == 0x5555

    dut._log.info("Overwrite test passed")


@cocotb.test()
async def test_idle_output_retention(dut):

    cocotb.start_soon(
        Clock(dut.clk, CLOCK_NS, unit="ns").start()
    )

    await reset(dut)

    await write_word(dut, 20, 0xBEEF)

    assert await read_word(dut, 20) == 0xBEEF

    for _ in range(10):

        await RisingEdge(dut.clk)
        await Timer(9, unit="ns")

        assert int(dut.rd_valid.value) == 0
        assert int(dut.rd_data.value) == 0xBEEF

    dut._log.info("Idle output retention passed")


@cocotb.test()
async def test_simultaneous_requests(dut):

    cocotb.start_soon(
        Clock(dut.clk, CLOCK_NS, unit="ns").start()
    )

    await reset(dut)

    await write_word(dut, 50, 0x1234)

    await FallingEdge(dut.clk)

    dut.wr_req.value = 1
    dut.rd_req.value = 1

    dut.wr_addr.value = 50
    dut.rd_addr.value = 50
    dut.wr_data.value = 0xFFFF

    await RisingEdge(dut.clk)
    await Timer(9, unit="ns")

    assert int(dut.rd_valid.value) == 0

    await FallingEdge(dut.clk)

    dut.wr_req.value = 0
    dut.rd_req.value = 0

    assert await read_word(dut, 50) == 0x1234

    dut._log.info("Simultaneous request rejection passed")


@cocotb.test()
async def test_reset_write_protection(dut):

    cocotb.start_soon(
        Clock(dut.clk, CLOCK_NS, unit="ns").start()
    )

    await reset(dut)

    await write_word(dut, 60, 0xCAFE)

    await FallingEdge(dut.clk)

    dut.rst_n.value = 0

    dut.wr_req.value = 1
    dut.wr_addr.value = 60
    dut.wr_data.value = 0x0000

    for _ in range(5):
        await RisingEdge(dut.clk)

    await FallingEdge(dut.clk)

    dut.wr_req.value = 0
    dut.rst_n.value = 1

    assert await read_word(dut, 60) == 0xCAFE

    dut._log.info("Reset write protection passed")