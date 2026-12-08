# AXI4-Lite SPI Master & SPI FND Controller

[한국어](README.ko.md)

An SPI master with an AXI4-Lite register interface, controlled by C code on a MicroBlaze
CPU, and an SPI slave that shows the received frames on the Basys3 4-digit 7-segment
display (FND). Both run on the same Basys3 board, connected through Pmod jumper wires.

**Individual work** · Verilog, Vivado (XSim), MicroBlaze / Vitis, Digilent Basys3 · Nov 2026

![block diagram](img/block_diagram.png)

## Design

### AXI SPI master IP (`spi_master_v1_0`)

| Offset | Register | Bits | Access | Use |
|---|---|---|---|---|
| 0x00 | CR | [7:0] clk_div | R/W | SCLK divider |
| 0x04 | SR | [0] busy | R | 1 while a byte is being sent |
| 0x08 | TDR | [7:0] tx_data | R/W | Writing starts a transfer |
| 0x0C | RDR | [7:0] rx_data | R | Received byte |

- **Start as a 1-clock pulse on the TDR write.** With a level start, the core would
  send again as soon as it returned to IDLE.
- **Completion by polling `SR.busy`.** The core's `done` is a 1-clock pulse that the CPU
  cannot catch by polling.
- **SPI core:** Mode 0 (CPOL = 0, CPHA = 0), MSB first, 4-state FSM
  (IDLE / START / DATA / STOP). SCLK = 100 MHz / (2 × (clk_div + 1)): 10 MHz in
  simulation (clk_div = 4), 1 MHz on the board (clk_div = 49). The MSB is put on MOSI in
  START, before the first rising edge, and `clk_div` is latched at the start of a byte.

### SPI FND controller (`spi_fnd_controller`)

- **`spi_slave`:** SCLK comes from outside, so it goes through a 3-stage synchronizer
  and edge detector (`rise = sync[2:1] == 2'b01`, `fall = sync[2:1] == 2'b10`). MOSI is
  delayed by the same amount to stay aligned. MISO changes 3 clocks (30 ns) after an
  SCLK falling edge, so the SCLK half-period must be at least 4 system clocks.
- **`fnd_frame_fsm`:** 5-byte frame `0xA5, SEG1, SEG2, SEG3, SEG4`. SEG1–3 go to buffers
  and all four digits update together on SEG4, so a broken frame never reaches the
  display. `0xA5` in any state restarts the frame. Each SEG byte holds a value 0–9/A–D in
  bits [3:0] and the decimal point in bit [4]; E = point only, F = blank.
- **`fnd_display`:** reuses my earlier `fnd_controller` sub-modules for 4-digit scanning.
- MISO echoes the previous received byte so the CPU can check each transfer.

![frame FSM](img/frame_fsm.png)

## Verification

Both testbenches check their results automatically.

**`tb_axi_spi`** (AXI write/read tasks, MISO looped back to MOSI)

```
CR readback = 4
PASS tx=aa rx=aa starts=1
PASS tx=55 rx=55 starts=1
PASS tx=3c rx=3c starts=1
PASS tx=ff rx=ff starts=1
PASS tx=00 rx=00 starts=1
total starts = 5 (expect 5), errors = 0
```

**`tb_spi_fnd`** (`spi_master` core → `spi_fnd_controller`)

```
PASS after reset (blank)    disp = 0f 0f 0f 0f
PASS frame 1234             disp = 01 02 03 04
PASS data w/o header ignored disp = 01 02 03 04
PASS partial frame no update disp = 01 02 03 04
PASS resync after partial   disp = 05 06 07 08
PASS dot on 2nd digit (12.34) disp = 01 12 03 04
PASS FND scan (pins match for all 8 positions)
errors = 0
```

**Board test** (Basys3, SCLK 1 MHz, master JB1–4 ↔ slave JC1–4): C test code sends
frames through the registers and compares each MISO echo, printing to UART.

| Test | Frames sent | FND | UART |
|---|---|---|---|
| 1 | normal frames, letters, point only | 12.34 → AbCd → point | no echo errors |
| 2 | 5678, broken frame, 4321 | 5678 kept → 4321 | no echo errors |
| 3 | counter every 10 ms | 00.00 → 99.99 | no echo errors |

![board test](img/board_test.png)

## Files

```
rtl/spi_master_v1_0.v          AXI IP top
rtl/spi_master_v1_0_S00_AXI.v  AXI4-Lite slave (Vivado IP template + CR/SR/TDR/RDR logic)
rtl/spi_master.v               SPI master core
rtl/spi_slave.v                SPI slave
rtl/spi_fnd_controller.v       spi_fnd_controller, fnd_frame_fsm, fnd_display
rtl/fnd_controller.v           4-digit FND scanning (reused)
tb/tb_axi_spi.sv, tb/tb_spi_fnd.sv
constraints/basys3.xdc
```

The MicroBlaze block design and the Vitis C code are not included.

## Run

The testbenches also run on Icarus Verilog:

```bash
iverilog -g2012 -o tb_axi_spi rtl/*.v tb/tb_axi_spi.sv && vvp -n tb_axi_spi
iverilog -g2012 -o tb_spi_fnd rtl/*.v tb/tb_spi_fnd.sv && vvp -n tb_spi_fnd
```
