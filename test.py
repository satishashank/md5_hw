import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer, RisingEdge
# driver.py
import cocotb
from cocotb.triggers import RisingEdge, FallingEdge
from hashlib import md5
import random


def md5_of_block(block_int):
    return md5(block_int).hexdigest()

def md5_pad_single_block(data: bytes) -> int:
    """
    MD5 pad a message < 64 bytes to a single 512-bit block.
    Returns the integer representation for DUT block_in.
    """
    msg = bytearray(data)

    # Step 1: append 0x80
    msg.append(0x80)

    # Step 2: pad with zeros until length = 56 bytes
    while len(msg) % 64 != 56:
        msg.append(0x00)

    # Step 3: append length in bits (8 bytes, little-endian)
    bit_len = len(data) * 8
    msg.extend(bit_len.to_bytes(8, byteorder="little"))

    assert len(msg) == 64  # must be exactly 512 bits now

    # Convert to integer for dut.block_in
    return int.from_bytes(msg, byteorder="little")

class HashDriver:
    def __init__(self, dut):
        self.dut = dut
        self.clk = dut.clk
        self.reset_n = dut.rst_n
        self.block_in = dut.block_in
        self.start = dut.start
        self.ready = dut.ready
        self._run_coroutine_obj = None
        self.data_queue = []
        self._restart()



    def _restart(self) -> None:
        if self._run_coroutine_obj is not None:
            self._run_coroutine_obj.kill()
        self._run_coroutine_obj = cocotb.start_soon(self._run())

    def add_data(self,data):
        self.data_queue.append(data)

    async def reset(self):
        """Reset sequence"""
        self.reset_n.value = 0
        await RisingEdge(self.clk)
        await RisingEdge(self.clk)
        self.reset_n.value = 1
        await RisingEdge(self.clk)
        await RisingEdge(self.clk)

    

    async def _run(self):
        while True:
            await RisingEdge(self.clk)
            if((self.ready.value == 1)&(len(self.data_queue)!=0)):
                self.start.value = 1
                self.block_in.value = self.data_queue.pop()
                await RisingEdge(self.clk)
                self.start.value = 0
class HashMonitor:
    def __init__(self, dut):
        self.dut = dut
        self.digest = dut.digest
        self.valid = dut.valid

        self.data_queue = []
        self._run_coroutine_obj = None
        self._restart()
    def _restart(self) -> None:
        if self._run_coroutine_obj is not None:
            self._run_coroutine_obj.kill()
        self._run_coroutine_obj = cocotb.start_soon(self._run())

    def get_data(self):
        if(len(self.data_queue) != 0):
            return self.data_queue.pop()
           
    
    async def _run(self):
        while True:
            await RisingEdge(self.valid)
            self.data_queue.append((self.digest.value))



@cocotb.test()
async def test(dut):
    # Create and start CLK
    cocotb.start_soon(Clock(dut.clk, 1, "ns").start())

    driver = HashDriver(dut)
    monitor = HashMonitor(dut)

    # Reset
    await Timer(5, "ns")
    await driver.reset()
    count = 100
    data_list = []
    

    for i in range(count):
        data = random.randbytes(20)
        padded_data= md5_pad_single_block(data)
        data_list.append(data)
        driver.add_data(padded_data)


    await Timer(2000, "ns") #long sim
    wrong = 0
    for i in range(count):
        d_dut = hex(monitor.get_data())
        d_python = "0x"+md5_of_block(data_list[i])
        cocotb.log.info(f"Digest DUT  = {d_dut}")
        cocotb.log.info(f"Digest TEST = {d_python}")
        if (int(d_dut,16) !=int(d_python,16)):
            wrong +=1
    
    assert wrong == 0


    
