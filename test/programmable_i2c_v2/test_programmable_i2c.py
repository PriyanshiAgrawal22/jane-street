import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, Timer, with_timeout

ROOT = Path(__file__).resolve().parents[2]

sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "test" / "programmable_uart"))
sys.path.insert(0, str(ROOT / "test" / "spi_full_duplex"))

from tools.assembler import assemble
from test_programmable_uart import reset, load_program, start_program
from test_spi_full_duplex import find_engine


async def i2c_slave(dut, acknowledge):
    prev_sda = 1
    prev_scl = 1
    slave_low = False

    started = False
    stopped = False
    ack_seen = False
    ack_finished = False

    received = 0
    count = 0
    ack_value = None

    for _ in range(20000):
        await FallingEdge(dut.clk)

        pins = int(dut.uio_out.value)
        oe = int(dut.uio_oe.value)

        assert (pins & oe & 3) == 0, "Active HIGH drive"

        master_low = bool(oe & 1)
        sda = int(not (master_low or slave_low))
        scl = int(not (oe & 2))

        if prev_sda == 1 and sda == 0 and prev_scl == scl == 1:
            assert not started, "Unexpected repeated START"
            started = True
            dut._log.info("I2C START detected")

        if started:
            if prev_scl == 0 and scl == 1:
                if count < 8:
                    received = (received << 1) | sda
                    count += 1
                    dut._log.info(f"Address bit {count}: {sda}")

                elif not ack_seen:
                    ack_seen = True
                    ack_value = sda
                    assert not master_low, "SDA not released"
                    dut._log.info(f"ACK clock: SDA={sda}")

            if prev_scl == 1 and scl == 0:
                if ack_seen:
                    slave_low = False
                    ack_finished = True
                elif count == 8:
                    slave_low = acknowledge and (received >> 1) == 0x50

            if prev_sda == 0 and sda == 1 and prev_scl == scl == 1:
                assert ack_finished, "Premature STOP"
                stopped = True
                dut._log.info("I2C STOP detected")

        sda = int(not (master_low or slave_low))
        dut.uio_in.value = sda | (scl << 1)

        prev_sda = sda
        prev_scl = scl

        if stopped:
            break

    assert started, "START missing"
    assert stopped, "STOP missing"
    assert count == 8, "Incorrect address length"
    assert ack_seen, "ACK missing"

    return received, ack_value


@cocotb.test()
async def test_programmable_i2c(dut):
    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = (ROOT / "programs" / "i2c_address_v2.asm").read_text()
    words = assemble(source)

    assert len(words) <= 32

    for acknowledge, expected in [(True, 0), (False, 1)]:
        await reset(dut)
        dut.uio_in.value = 3

        await load_program(dut, words)

        slave = cocotb.start_soon(
            i2c_slave(dut, acknowledge)
        )

        await start_program(dut)

        received, bus_ack = await with_timeout(
            slave, 1, "ms"
        )

        await Timer(10000, unit="ns")

        assert received == 0xA0
        assert bus_ack == expected

        engine = find_engine(dut)
        assert engine is not None, "Engine not found"

        master_ack = int(engine.regs[3].value)

        assert master_ack == expected
        assert (int(dut.uo_out.value) & 1) == 0
        assert (int(dut.uio_oe.value) & 3) == 0

        dut._log.info(
            f"I2C PASSED: Byte=0x{received:02X}, ACK={master_ack}"
        )
