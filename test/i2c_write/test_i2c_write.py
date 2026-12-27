import sys
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, Timer, with_timeout

ROOT = Path(__file__).resolve().parents[2]

sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "test" / "programmable_uart"))

from assembler import assemble
from test_programmable_uart import (
    reset,
    load_program,
    start_program,
)


async def i2c_slave(dut, nack_byte=None):

    previous_sda = 1
    previous_scl = 1

    slave_low = False
    started = False

    received = []
    ack_values = []

    bit_count = 0
    current_byte = 0
    phase = "DATA"

    while True:

        await FallingEdge(dut.clk)

        oe = int(dut.uio_oe.value)
        out = int(dut.uio_out.value)

        # Verify open-drain operation
        assert (oe & out & 0x03) == 0, (
            "Master actively drove I2C line high"
        )

        scl = int(not (oe & 0x02))
        master_low = bool(oe & 0x01)

        falling = previous_scl == 1 and scl == 0
        rising = previous_scl == 0 and scl == 1

        if started and falling:

            if phase == "ACK_SETUP":

                slave_low = len(received) != nack_byte
                phase = "ACK"

            elif phase == "ACK_DONE":

                slave_low = False

                if ack_values[-1] == 1:
                    phase = "STOP"
                elif len(received) == 2:
                    phase = "STOP"
                else:
                    phase = "DATA"

        sda = int(not (master_low or slave_low))

        # Resolve the external open-drain bus
        dut.uio_in.value = sda | (scl << 1)

        # START condition
        if previous_sda == 1 and sda == 0 and scl == 1:

            assert not started, "Unexpected repeated START"
            started = True

        if started and rising:

            if phase == "DATA":

                current_byte = (current_byte << 1) | sda
                bit_count += 1

                if bit_count == 8:

                    received.append(current_byte)

                    dut._log.info(
                        f"Received byte: 0x{current_byte:02X}"
                    )

                    current_byte = 0
                    bit_count = 0
                    phase = "ACK_SETUP"

            elif phase == "ACK":

                assert not master_low, (
                    "Master did not release SDA during ACK"
                )

                ack_values.append(sda)
                phase = "ACK_DONE"

        # STOP condition
        if (
            started
            and previous_sda == 0
            and sda == 1
            and scl == 1
            and previous_scl == 1
        ):

            assert phase == "STOP", "Premature STOP"

            return received, ack_values

        previous_sda = sda
        previous_scl = scl


@cocotb.test()
async def test_i2c_write(dut):

    cocotb.start_soon(
        Clock(dut.clk, 20, unit="ns").start()
    )

    source = (
        ROOT / "programs" / "i2c_write.asm"
    ).read_text()

    words = assemble(source)

    assert len(words) == 32

    cases = [
        (None, [0xA0, 0xB2], [0, 0]),
        (1, [0xA0], [1]),
        (2, [0xA0, 0xB2], [0, 1]),
    ]

    for nack_byte, expected_data, expected_ack in cases:

        await reset(dut)

        dut.uio_in.value = 0x03

        await load_program(dut, words)

        slave_task = cocotb.start_soon(
            i2c_slave(dut, nack_byte)
        )

        await start_program(dut)

        received, ack_values = await with_timeout(
            slave_task, 1, "ms"
        )

        await Timer(10000, unit="ns")

        assert received == expected_data, (
            f"Expected {expected_data}, received {received}"
        )

        assert ack_values == expected_ack, (
            f"Expected ACK values {expected_ack}, "
            f"received {ack_values}"
        )

        assert int(dut.uio_oe.value) & 0x03 == 0, (
            "I2C bus was not released"
        )

        assert int(dut.uo_out.value) & 0x01 == 0, (
            "Engine did not halt"
        )

        dut._log.info(
            f"I2C WRITE PASSED: "
            f"nack_byte={nack_byte}, "
            f"data={received}, "
            f"ack={ack_values}"
        )