# AXI4-Lite SPI Master & SPI FND Controller

[English](README.md)

MicroBlaze CPU의 C 코드로 제어하는 AXI4-Lite 레지스터 인터페이스 SPI Master와, 수신한
프레임을 Basys3 4자리 7세그먼트(FND)에 표시하는 SPI Slave입니다. 둘 다 같은 Basys3
보드에 올리고 Pmod 점퍼선으로 연결했습니다.

**개인 과제** · Verilog, Vivado (XSim), MicroBlaze / Vitis, Digilent Basys3 · 2026.11

![블록도](img/block_diagram.png)

## 설계

### AXI SPI Master IP (`spi_master_v1_0`)

| 오프셋 | 레지스터 | 비트 | 접근 | 역할 |
|---|---|---|---|---|
| 0x00 | CR | [7:0] clk_div | R/W | SCLK 분주값 |
| 0x04 | SR | [0] busy | R | 전송 중 1 |
| 0x08 | TDR | [7:0] tx_data | R/W | 쓰는 순간 전송 시작 |
| 0x0C | RDR | [7:0] rx_data | R | 수신 바이트 |

- **TDR 쓰기 순간 start 1클럭 펄스.** start를 레벨로 연결하면 IDLE로 돌아오자마자 다시
  전송합니다.
- **`SR.busy` 폴링으로 완료 판정.** 코어의 `done`은 1클럭 펄스라 CPU가 폴링으로 잡을 수
  없습니다.
- **SPI 코어:** Mode 0 (CPOL = 0, CPHA = 0), MSB 우선, 4상태 FSM (IDLE / START / DATA /
  STOP). SCLK = 100 MHz / (2 × (clk_div + 1)) — 시뮬레이션 10 MHz (clk_div = 4), 보드
  1 MHz (clk_div = 49). START 상태에서 첫 상승 에지 전에 MSB를 MOSI에 내보내고, 전송
  시작 시점에 `clk_div`를 래치합니다.

### SPI FND Controller (`spi_fnd_controller`)

- **`spi_slave`:** SCLK가 외부에서 들어오므로 3단 동기화 후 에지를 검출합니다
  (`rise = sync[2:1] == 2'b01`, `fall = sync[2:1] == 2'b10`). MOSI도 같은 깊이로 지연해
  정렬합니다. SCLK 하강 후 MISO가 바뀌기까지 3클럭(30 ns)이 걸리므로 SCLK 반주기는
  시스템 클럭 4개 이상이어야 합니다.
- **`fnd_frame_fsm`:** 5바이트 프레임 `0xA5, SEG1, SEG2, SEG3, SEG4`. SEG1~3은 버퍼에
  저장하고 SEG4에서 4자리를 동시에 갱신해, 끊긴 프레임은 표시에 반영되지 않습니다.
  어느 상태에서든 `0xA5`가 오면 프레임을 다시 시작합니다. SEG 바이트는 [3:0]에 값
  0~9/A~D, [4]에 점을 담습니다(E = 점만, F = 꺼짐).
- **`fnd_display`:** 이전 과제에서 만든 `fnd_controller` 하위 모듈을 재사용해 4자리를
  스캔합니다.
- MISO는 직전 수신 바이트를 에코해, CPU가 전송마다 통신을 확인할 수 있습니다.

![프레임 FSM](img/frame_fsm.png)

## 검증

두 테스트벤치 모두 결과를 자동 판정합니다.

**`tb_axi_spi`** (AXI 쓰기/읽기 task, MISO = MOSI 루프백)

```
CR readback = 4
PASS tx=aa rx=aa starts=1
PASS tx=55 rx=55 starts=1
PASS tx=3c rx=3c starts=1
PASS tx=ff rx=ff starts=1
PASS tx=00 rx=00 starts=1
total starts = 5 (expect 5), errors = 0
```

**`tb_spi_fnd`** (`spi_master` 코어 → `spi_fnd_controller`)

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

**보드 검증** (Basys3, SCLK 1 MHz, Master JB1~4 ↔ Slave JC1~4): C 테스트 코드가
레지스터로 프레임을 보내고, 바이트마다 MISO 에코를 비교해 UART로 출력합니다.

| Test | 송신 프레임 | FND | UART |
|---|---|---|---|
| 1 | 정상 프레임, 문자, 점만 | 12.34 → AbCd → 점 | 에코 오류 없음 |
| 2 | 5678, 끊긴 프레임, 4321 | 5678 유지 → 4321 | 에코 오류 없음 |
| 3 | 10 ms마다 카운터 | 00.00 → 99.99 | 에코 오류 없음 |

![보드 검증](img/board_test.png)

## 파일

```
rtl/spi_master_v1_0.v          AXI IP 최상위
rtl/spi_master_v1_0_S00_AXI.v  AXI4-Lite Slave (Vivado IP 템플릿 + CR/SR/TDR/RDR 로직)
rtl/spi_master.v               SPI Master 코어
rtl/spi_slave.v                SPI Slave
rtl/spi_fnd_controller.v       spi_fnd_controller, fnd_frame_fsm, fnd_display
rtl/fnd_controller.v           4자리 FND 스캔 (재사용)
tb/tb_axi_spi.sv, tb/tb_spi_fnd.sv
constraints/basys3.xdc
```

MicroBlaze 블록 디자인과 Vitis C 코드는 포함하지 않았습니다.

## 실행

테스트벤치는 Icarus Verilog에서도 돌아갑니다.

```bash
iverilog -g2012 -o tb_axi_spi rtl/*.v tb/tb_axi_spi.sv && vvp -n tb_axi_spi
iverilog -g2012 -o tb_spi_fnd rtl/*.v tb/tb_spi_fnd.sv && vvp -n tb_spi_fnd
```
