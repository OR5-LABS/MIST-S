"""
cocotb verification suite for MIST-S (mist_s_soc).
"""
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge

@cocotb.test()
async def test_mist_s_bringup(dut):
    """Test bring-up and retirement on MIST-S"""
    clock = Clock(dut.clk, 10, units="ns")
    cocotb.start_soon(clock.start())

    # Pre-load IMEM:
    # 0: addi x1, x0, 10
    # 4: lui  x2, 0x20000
    # 8: sw   x1, 0(x2)  -> tohost = 10
    # c: j    c
    prog = [0x00a00093, 0x20000137, 0x00112023, 0x0000006f]
    for idx, word in enumerate(prog):
        dut.imem[idx].value = word

    dut.rst.value = 1
    for _ in range(5):
        await RisingEdge(dut.clk)
    dut.rst.value = 0

    tohost_seen = False
    for cyc in range(500):
        await RisingEdge(dut.clk)
        if int(dut.tohost_we.value) == 1:
            val = int(dut.tohost.value)
            dut._log.info(f"Cycle {cyc}: tohost write observed = 0x{val:08x}")
            tohost_seen = True
            break

    assert tohost_seen, "Timeout waiting for tohost write"
    dut._log.info("MIST-S cocotb bring-up test PASSED!")
