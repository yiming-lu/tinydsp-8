"""Pin-level tests shared by RTL and gate-level simulation."""

import os
import random

import cocotb
from cocotb.triggers import Timer

from golden import format_result, mac_step, signed


class Bus:
    def __init__(self, dut):
        self.dut = dut

    async def cycle(self, addr=3, data=0, write=False):
        self.dut.clk.value = 0
        self.dut.ui_in.value = data & 255
        self.dut.uio_in.value = addr | (8 if write else 0)
        await Timer(50, unit="ns")
        self.dut.clk.value = 1
        await Timer(50, unit="ns")
        return int(self.dut.uo_out.value)

    async def reset(self, enabled=True):
        self.dut.ena.value = enabled
        self.dut.rst_n.value = 0
        await self.cycle()
        self.dut.rst_n.value = 1
        assert await self.cycle() == 0
        assert int(self.dut.uio_oe.value) == 0x30
        assert int(self.dut.uio_out.value) == 0

    async def write(self, addr, value):
        await self.cycle(addr, value, write=True)

    async def read_word(self, addr):
        value = 0
        for index in range(3):
            value |= (await self.cycle(addr + index)) << (index * 8)
        return signed(value, 24)

    async def execute(self, command, perturb=False, latency=9):
        assert await self.cycle(3, command, write=True) == 1
        assert int(self.dut.uio_out.value) == 0x10
        for index in range(latency - 1):
            if perturb and index == 2:
                self.dut.ena.value = 0
                assert await self.cycle() == 1
                assert await self.cycle(3, 3, write=True) == 1
                self.dut.ena.value = 1
            assert await self.cycle(3, 3, write=perturb) == 1
        status = await self.cycle(3, 3, write=perturb)
        assert status & 3 == 2
        assert int(self.dut.uio_out.value) == 0x20
        return bool(status & 4)


@cocotb.test()
async def signed_products(dut):
    bus = Bus(dut)
    await bus.reset()
    edge = (-128, -127, -65, -2, -1, 0, 1, 2, 63, 126, 127)
    rng = random.Random(284)
    if os.getenv("EXHAUSTIVE") == "1":
        vectors = [(a, b) for a in range(-128, 128) for b in range(-128, 128)]
    else:
        vectors = [(a, b) for a in edge for b in edge]
        vectors += [(rng.randrange(-128, 128), rng.randrange(-128, 128)) for _ in range(256)]
    for a, b in vectors:
        await bus.write(0, a)
        await bus.write(1, b)
        assert not await bus.execute(1)
        assert await bus.read_word(0) == a * b, (a, b)


@cocotb.test()
async def configuration_and_control(dut):
    bus = Bus(dut)
    await bus.reset(enabled=False)
    await bus.write(0, 90)
    await bus.write(2, 255)
    dut.ena.value = 1
    assert await bus.cycle(7) == 0
    await bus.write(1, 3)
    assert not await bus.execute(1)
    assert await bus.read_word(4) == 0
    for a in (-127, 127):
        await bus.write(0, a)
        await bus.write(1, 127)
        assert not await bus.execute(1, perturb=True)
        raw = a * 127
        for config in (0, 1, 3, 7, 23, 24, 31, 32, 33, 128, 129, 135, 160, 255):
            await bus.write(2, config)
            assert await bus.cycle(7) == config
            assert await bus.read_word(0) == format_result(raw, config)
            assert await bus.read_word(4) == raw
    await bus.write(3, 255)
    assert await bus.cycle() == 2
    await bus.write(3, 3)
    assert await bus.cycle() == 0
    assert await bus.read_word(4) == 0
    await bus.write(3, 2)
    await bus.cycle()
    await bus.reset(enabled=False)
    dut.ena.value = 1
    assert await bus.read_word(4) == 0


@cocotb.test()
async def mac_wrap_and_saturation(dut):
    bus = Bus(dut)
    await bus.reset()
    for a, b in ((-128, -128), (-128, 127)):
        for saturation in (False, True):
            await bus.write(3, 3)
            await bus.write(0, a)
            await bus.write(1, b)
            await bus.write(2, 64 if saturation else 0)
            accumulator = 0
            overflow_count = 0
            for _ in range(((1 << 23) // abs(a * b)) + 3):
                accumulator, overflow = mac_step(a, b, accumulator, True, saturation)
                assert await bus.execute(2) == overflow
                assert await bus.read_word(4) == accumulator
                overflow_count += int(overflow)
            assert overflow_count > 0
            # An opposite-sign product must move the accumulator away from the rail.
            await bus.write(1, 127 if b == -128 else -128)
            accumulator, overflow = mac_step(a, 127 if b == -128 else -128,
                                             accumulator, True, saturation)
            assert await bus.execute(2) == overflow
            assert await bus.read_word(4) == accumulator

    rng = random.Random(164)
    for _ in range(128):
        a, b = rng.randrange(-128, 128), rng.randrange(-128, 128)
        config = rng.randrange(256)
        use_mac = bool(rng.randrange(2))
        await bus.write(0, a)
        await bus.write(1, b)
        await bus.write(2, config)
        accumulator, overflow = mac_step(a, b, accumulator, use_mac, bool(config & 64))
        assert await bus.execute(2 if use_mac else 1) == overflow
        assert await bus.read_word(4) == accumulator
        assert await bus.read_word(0) == format_result(accumulator, config)


@cocotb.test()
async def dual_dot_product(dut):
    bus = Bus(dut)
    await bus.reset()

    async def operands(values):
        for addr, value in zip((0, 1, 4, 5), values):
            await bus.write(addr, value)

    rng = random.Random(497)
    vectors = [(-128, -128, -128, -128), (-128, 127, 127, -128),
               (127, 127, -128, 127), (0, 0, -128, -128)]
    vectors += [tuple(rng.randrange(-128, 128) for _ in range(4)) for _ in range(128)]
    for a, b, c, d in vectors:
        await operands((a, b, c, d))
        assert not await bus.execute(4, perturb=True, latency=10)
        assert await bus.read_word(4) == a * b + c * d

    for a, b in ((-128, -128), (-128, 127)):
        for saturate in (False, True):
            await bus.write(3, 3)
            await bus.write(2, 64 if saturate else 0)
            await operands((a, b, a, b))
            accumulator = 0
            overflows = 0
            for _ in range(262):
                exact = accumulator + 2 * a * b
                overflow = not -(1 << 23) <= exact < (1 << 23)
                if saturate:
                    accumulator = min((1 << 23) - 1, max(-(1 << 23), exact))
                else:
                    accumulator = signed(exact, 24)
                assert await bus.execute(5, latency=10) == overflow
                assert await bus.read_word(4) == accumulator
                overflows += overflow
            assert overflows


@cocotb.test()
async def programmable_fir(dut):
    bus = Bus(dut)
    await bus.reset()

    async def program_coefficients(coefficients):
        for index, coefficient in enumerate(coefficients):
            await bus.write(6, index)
            await bus.write(7, coefficient)

    rng = random.Random(164)
    for coefficients, samples in (
        ((4, -3, 2, -1), [1, 0, 0, 0, 0]),
        ((-128, -128, -128, -128), [-128] * 5),
        ((127, -1, 53, -128), [rng.randrange(-128, 128) for _ in range(96)]),
    ):
        await bus.write(3, 7)
        await program_coefficients(coefficients)
        history = [0] * 4
        for sample in samples:
            config = rng.randrange(256)
            await bus.write(2, config)
            await bus.write(0, sample)
            assert not await bus.execute(6, perturb=True, latency=19)
            history = [sample] + history[:3]
            raw = sum(x * h for x, h in zip(history, coefficients))
            assert await bus.read_word(4) == raw
            assert await bus.read_word(0) == format_result(raw, config)

    # Reset during a filter operation clears history and cancels both lanes.
    await bus.write(3, 6)
    await bus.cycle()
    await bus.reset(enabled=False)
    dut.ena.value = 1
    await program_coefficients((1, 2, 3, 4))
    await bus.write(0, -37)
    assert not await bus.execute(6, latency=19)
    assert await bus.read_word(4) == -37


@cocotb.test()
async def configurable_rounding(dut):
    bus = Bus(dut)
    await bus.reset()
    vectors = [(1, 1), (-1, 1), (3, 1), (-3, 1), (5, 1), (-5, 1),
               (15, 17), (-17, 15), (-1, -128), (-17, 17), (127, 127),
               (-128, -128), (-128, 127)]
    for a, b in vectors:
        await bus.write(0, a)
        await bus.write(1, b)
        assert not await bus.execute(1)
        raw = a * b
        for shift in (0, 1, 2, 3, 8, 15, 16, 23, 24, 25, 31):
            for flags in (0, 32, 128, 160):
                config = shift | flags
                await bus.write(2, config)
                await bus.write(3, 8)
                scale = 1 << shift
                rounded = (2 * raw + scale) // (2 * scale)
                assert await bus.read_word(0) == format_result(rounded, flags), (raw, config)
                assert await bus.read_word(4) == raw
                await bus.write(3, 9)
                assert await bus.read_word(0) == format_result(raw, config)

    # A busy command must not disable rounding. Reset must restore truncation.
    await bus.write(0, -3)
    await bus.write(1, 1)
    await bus.write(2, 1)
    await bus.write(3, 8)
    assert await bus.cycle(3, 1, write=True) == 1
    for _ in range(8):
        assert await bus.cycle(3, 9, write=True) == 1
    assert await bus.cycle() == 2
    assert await bus.read_word(0) == -1
    await bus.reset()
    await bus.write(0, -3)
    await bus.write(1, 1)
    await bus.write(2, 1)
    assert not await bus.execute(1)
    assert await bus.read_word(0) == -2
