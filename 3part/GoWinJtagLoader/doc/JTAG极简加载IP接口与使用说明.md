# JTAG 极简 RAM 加载 IP 接口与使用说明

- 日期：2026-11-29
- 状态：接口说明与可复用 RTL 已整理；以文末验证记录为准，不代表任意 FPGA PHY 或 Wishbone 从设备均已实板验证。
- 适用实现：固定 33-bit USER1 扫描协议、32-bit Wishbone-like 单字 RAM 访问、USER2 8-bit 状态字。

## 1. 文件与层次

| 文件 | 职责 | 是否依赖 Gowin 原语 |
|---|---|---|
| `servant/jtag_user1_word_loader_core.v` | USER1/USER2 扫描寄存器、TCK 与系统时钟间单 token 握手、命令模式和状态 | 否 |
| `servant/jtag_user1_word_loader_ram.v` | 解码 token、24-bit byte 地址、32-bit RAM Wishbone-like 读写、地址累加及错误输出 | 否 |
| `servant/jtag_user1_word_loader_ip.v` | 将扫描 core 与 RAM controller 合成一个可复用模块 | 否 |
| `servant/gw_jtag_user1_word_loader.v` | `GW_JTAG` TAP 与通用 IP 的 Gowin 适配层，含当前板测用的 8 级 TCK LUT 延迟 | 是 |
| `servant/servant_tangnano4k_word_loader.v` | Tang Nano 4K 示例集成：时钟/复位、SERV hold、RAM 共享和 Gowin 适配 | 是 |
| `examples/jtag_user1_word_loader_ip_example.v` | 无厂商依赖的最小封装示例：TAP、RAM master 和 SERV reset 接线 | 否 |
| `script/tangnano4k_jtag_word_loader.py` | FTDI D2XX/MPSSE 主机端 `.bin` 加载、读回比较及状态检查 | 否（主机运行需 D2XX） |

通用逻辑的 FuseSoC core 是根目录 `jtag_user1_word_loader.core`，top 为 `jtag_user1_word_loader_ip`。Gowin 板级工程仍由 `servant.core` 的 `tangnano4k_word_loader` target 生成。

## 2. 通用 RTL 接口

顶层：`jtag_user1_word_loader_ip #(.MEM_BYTES(16384))`。

### JTAG 扫描侧

| 端口 | 方向 | 含义 |
|---|---|---|
| `i_jtag_tck` | in | JTAG DR 移位时钟；由 PHY 输出 |
| `i_jtag_tdi` | in | 当前 DR 扫描输入位 |
| `i_jtag_capture_shift` | in | USER1/USER2 被选中且 TAP 处于 Capture-DR 或 Shift-DR 时有效 |
| `i_jtag_update` | in | USER1/USER2 被选中且 TAP 处于 Update-DR 时有效；完整 USER1 token 在此提交 |
| `i_jtag_user1` | in | 当前 IR 选择 USER1（Gowin实现值 `0x42`） |
| `i_jtag_user2` | in | 当前 IR 选择 USER2（Gowin实现值 `0x43`） |
| `o_jtag_tdo` | out | 当前扫描链移出位；USER1 回传 RAM 数据，USER2 回传状态 |

`capture_shift` 与 `update` 应反映 TAP 的 DR 状态限定信号，而不是将 TCK/TMS 原始引脚直接代替。通用顶层不含 TAP 状态机、IR 解码、引脚缓冲或电平转换；其他厂商 PHY 必须提供等价信号，并验证采样边沿、Capture/Shift/Update 时序以及 TDO 建立时间。

### 系统与 RAM 主设备侧

| 端口 | 方向 | 含义 |
|---|---|---|
| `i_sys_clk` | in | 加载控制器与系统逻辑使用的时钟 |
| `i_rst` | in | 系统时钟域复位，高有效；同时复位扫描控制状态 |
| `o_wb_adr[31:0]` | out | 32-bit 字节地址；高 8 位固定为 0，低 24 位来自 `SET_ADDR`/地址累加器 |
| `o_wb_dat[31:0]` | out | 写数据；数据 token 原样作为完整 word |
| `o_wb_sel[3:0]` | out | 固定 `4'b1111`，每次访问完整 32-bit word |
| `o_wb_we` | out | 1 为写，0 为读 |
| `o_wb_cyc` | out | 当前单字访问请求；地址、方向、写数据在请求完成前保持稳定 |
| `i_wb_rdt[31:0]` | in | 读数据，在 ACK 被采样时锁存 |
| `i_wb_ack` | in | 当前请求成功完成 |
| `i_wb_error` | in | 当前请求错误完成；优先于 ACK 处理 |
| `o_serv_hold` | out | 高有效 SERV 挂起请求；由系统集成层连接到 CPU reset/enable |
| `o_status[7:0]` | out | 同 USER2 的 8-bit 状态字；用于板级观测或调试 |

该总线是项目内精简的 Wishbone-like master：没有 `STB`/`CTI`/`BTE`，一次只允许一个 word 访问。接普通 Wishbone Classic 从设备时，将 `STB` 接 `CYC`，并确保单个 ACK/ERR 响应有效到控制器采样。控制器只在挂起周期 `wb_cycle_pending` 后采样 ACK/ERR；从设备不要只在 CYC 首次拉高的同一边沿产生一个已经消失的 ACK 脉冲。建议从设备在请求被识别后寄存应答，保持到请求完成。

地址是 24-bit byte address，必须 4-byte 对齐且小于 `MEM_BYTES`。对 16 KiB RAM，合法范围为 `0x000000` 到 `0x003FFC`。每次已 ACK 的读/写后，内部串行地址累加器加 4。`MEM_BYTES` 应设为正数且不超过 `0x01000000`；此参数没有自动推断 RAM 大小的机制，必须与集成的实际可访问区一致。

### SERV 与 RAM 的集成责任

IP 只输出 `o_serv_hold`，不替集成工程复位 SERV，也不拥有 RAM。集成 top 必须：

1. 用 `o_serv_hold` 阻止 SERV 执行/发出 RAM 请求（本项目示例将其接入 SERV reset）。
2. 在 CPU 与 loader 共享 RAM 时，按 `o_serv_hold` 选择请求源；loader 挂起期间 CPU 不应继续写 RAM。
3. 将 RAM 的读数据、ACK 和错误返回 loader，并避免 CPU 与 loader 同时获准访问。
4. 复位后按产品需求决定 SERV 默认运行还是保持复位。当前 IP 的 `SERV_HOLD` 状态复位为 0，即默认不挂起；主机须显式发送 `HOLD_SERV` 后装载。

### 最小实例化示例

可直接参考 [`examples/jtag_user1_word_loader_ip_example.v`](../examples/jtag_user1_word_loader_ip_example.v)。该模块不实现具体 TAP 或 RAM，只展示通用 IP 的端口映射，并演示将 `o_serv_hold` 合并到 SERV reset。SoC 仍需将 `wb_*` 接到真实 RAM/仲裁器，并将 TAP qualifiers 接到所用 PHY；此示例不替代完整板级实现。

典型 SoC 接线的关键部分如下：

```verilog
wire [31:0] loader_adr, loader_dat, loader_rdt;
wire [3:0]  loader_sel;
wire loader_we, loader_cyc, loader_ack, loader_error;
wire serv_hold;
wire [7:0] loader_status;

jtag_user1_word_loader_ip #(.MEM_BYTES(16384)) loader (
    .i_sys_clk(sys_clk), .i_rst(sys_rst),
    .i_jtag_tck(tap_tck), .i_jtag_tdi(tap_tdi),
    .i_jtag_capture_shift(tap_capture_shift), .i_jtag_update(tap_update),
    .i_jtag_user1(tap_user1), .i_jtag_user2(tap_user2),
    .o_jtag_tdo(tap_tdo),
    .o_wb_adr(loader_adr), .o_wb_dat(loader_dat),
    .o_wb_sel(loader_sel), .o_wb_we(loader_we), .o_wb_cyc(loader_cyc),
    .i_wb_rdt(loader_rdt), .i_wb_ack(loader_ack),
    .i_wb_error(loader_error), .o_serv_hold(serv_hold),
    .o_status(loader_status)
);

assign serv_reset = sys_rst | serv_hold;
```

当 `serv_hold=1` 时，RAM mux/仲裁器选择 `loader_*` 请求；否则选择 SERV 请求。更完整的 Tang Nano 4K 示例（包括 Gowin PHY、RAM 和 SERV）见 [`servant/servant_tangnano4k_word_loader.v`](../servant/servant_tangnano4k_word_loader.v)。

## 3. 33-bit 协议

每个 token 是独立的 33-bit DR scan，LSB-first。`bit[32]=1` 表示控制 token，`bit[32]=0` 表示数据 token。控制 token 的 `[31:24]` 为 opcode，`[23:0]` 为参数。

| Opcode | 名称 | 行为 |
|---:|---|---|
| `0x01` | `SET_ADDR` | `[23:0]` 设置 24-bit byte address |
| `0x02` | `WRITE` | 进入写数据模式；后续每个数据 token 写一个 32-bit word |
| `0x03` | `READ` | 进入读模式并立即读取当前地址的首个 word |
| `0x04` | `HOLD_SERV` | 挂起 SERV，开始新的装载会话并清除 sticky 错误位 |
| `0x05` | `RESUME_SERV` | 解除挂起；地址从何处执行由系统复位向量/集成决定 |
| `0x06` | `READ_DATA_END` | 结束读模式；此扫描需采样 TDO 以取回预取的末 word |

写入流程：`HOLD_SERV` → `SET_ADDR(start)` → `WRITE` → N 个数据 token。下一控制 token 结束写模式，不需要写结束 token。

读取流程：`SET_ADDR(start)` → `READ` → N−1 个数据 token continuation → `READ_DATA_END`。`READ` 命令触发首读；每个 continuation scan 的 TDO 返回前一个已完成的 word，并在 Update-DR 后启动下一次读；结束扫描返回第 N 个 word。主机应为 continuation 与结束扫描启用 TDO 采样。N 由主机文件长度决定，FPGA 不维护事务长度。

TCK 域只保留一个 token mailbox。系统域确认 token 被接收/处理后，TCK 域才重新空闲；若主机在忙时提交新 token，新 token 会被丢弃，`OVERFLOW` sticky 置位。主机协议不含每 token 等待；在当前 CLI 中，每次扫描后插入 32 个空闲 TCK，以适配系统侧处理时间。其它主机或更快 TCK 必须重新验证不会造成溢出。

### USER2 状态位

USER2 IR=`0x43`，单次 8-bit DR scan 移出一个完整状态字节，bit 0 先出。状态位不是 IEEE JTAG 标准规定字段，而是本 IP 的协议定义。

| 位 | 字段 | 说明 |
|---:|---|---|
| 0 | `OVERFLOW` | 忙时 token 被丢弃；sticky |
| 1 | `ADDRESS_ERROR` | 地址越界或未对齐；sticky |
| 2 | `WB_ERROR` | RAM 总线返回错误；sticky |
| 3 | `BUSY` | token mailbox、总线访问或串行地址递增尚未完成 |
| 4 | `SERV_HOLD` | SERV 当前挂起 |
| 5 | `WRITE_MODE` | 当前数据 token 按写处理 |
| 6 | `READ_MODE` | 当前数据 token 按读处理 |
| 7 | 保留 | 读为 0 |

Sticky 错误在复位或新的、已被接受的 `HOLD_SERV` 时清除。若 HOLD 因 mailbox 忙而丢弃，不会清除旧状态。状态由系统域同步到 TCK 域后回读，属于异步状态的同步采样，不提供实时硬件握手。

## 4. PC CLI 使用

脚本：`script/tangnano4k_jtag_word_loader.py`。它使用板载 FTDI/BL702 的 D2XX MPSSE 通道，要求 FPGA 已经运行包含该 JTAG loader 的 bitstream。该命令只写活动 SRAM，不下载 `.fs`，也不写板载 Flash。

```powershell
python script/tangnano4k_jtag_word_loader.py path\to\program.bin
```

参数：

```text
--ftd2xx <path>   D2XX DLL 路径；默认值来自 tangnano4k_gpio_jtag_loopback.py
--channel {0,1}   FTDI 通道；默认 0（板载 USB Debugger 的 JTAG 通道）
--log <path>      日志文件；默认写入 build/jtag_word_loader_cli_logs/
```

输入必须为 1 至 16384 字节的 raw `.bin`。空文件和超长文件拒绝；短文件只补零到 4-byte 对齐。CLI 会挂起 SERV、写入、逐 word 读回比较、检查 USER2 错误状态，成功后恢复 SERV。失败时若 HOLD 已被接受，CLI 不主动恢复，板上 SERV 保持挂起，避免执行未验证映像。默认日志包含字节数、耗时、读回结果和状态检查。

先查看参数：

```powershell
python script/tangnano4k_jtag_word_loader.py --help
```

## 5. 复用步骤

1. 将 `jtag_user1_word_loader.core` 所在目录加入 FuseSoC library 搜索路径。使用 `fusesoc core-info stonechs:serv:jtag_user1_word_loader:0.1.0` 查看 core 元数据；将该 core 作为依赖加入 SoC 工程，或把 `core.v`、`ram.v`、`ip.v` 三个文件加入已有工程。该通用 RTL core 本身不指定 FPGA flow/tool，因此不能单独以 `fusesoc run` 构建位流。
2. 若已有 JTAG PHY，实例化 `jtag_user1_word_loader_ip`，将 TAP 的 DR qualifiers、USER1/USER2 选择和 TDO 对接，并按端口表连接系统时钟、复位和总线。
3. 若目标为 Gowin 且可用 `GW_JTAG`，可复用 `gw_jtag_user1_word_loader`。当前封装把 `GW_JTAG` 与通用 IP 集成，但含 Tang Nano 4K 已有的八级 LUT 延迟链；其他器件/时钟/布线不可默认照搬，先验证 TDI/TCK 采样关系和 TDO 时序。
4. 将 `o_serv_hold`、总线仲裁和 RAM 读数据接入目标 SoC；确认请求期间地址和控制稳定，ACK/ERR 方式匹配本控制器。
5. 使用兼容协议的主机软件。现有 Python CLI 的 D2XX/MPSSE 命令按 Tang Nano 4K 板载 BL702 行为编写；其他 FTDI桥接固件或 JTAG 控制器需移植 PHY 命令层，不能只换 DLL 就认为兼容。
6. 先跑仿真及综合，再检查目标板 USER1/USER2 ID/读写回环、USER2 溢出与错误位、SERV hold/resume、最大数据映像耗时。

## 6. 当前验证边界与已知限制

- 通用 RTL 是 PHY-independent 的协议/总线逻辑，不意味着其 TCK 输入已有跨厂商时序认证。厂商 TAP 原语、扫描时序、电气属性和 I/O 约束仍由集成方验证。
- Gowin 封装复用现有板测的八级 LUT TCK 延迟。它针对当前板卡和已有配置，不是通用 CDC 方案，也没有 TA1132 相关时序警告的正式约束豁免。
- 总线为单 outstanding、CYC-only Wishbone-like；它不是完整 Wishbone B4 master。
- 开环 CLI 每条 token scan 后固定插入 32 个空闲 TCK，不具备 host backpressure。系统侧忙时会丢 token 并由 USER2 sticky 标志报告。
- `MEM_BYTES` 只限制 loader 访问；集成层还必须确认对应 RAM 真正存在且仲裁安全。
- 板级 CLI 与 MPSSE 适配仍面向 Tang Nano 4K。通用 RTL 不自动使 PC 软件兼容其它板卡。
- 本次重构需分别记录通用 RTL 仿真、Tang Nano 4K 工程构建/综合与实板验证；某一项通过不代表其它项通过。

## 7. 验证记录

- Icarus Verilog：`iverilog -g2012 -s jtag_user1_word_loader_ip servant/jtag_user1_word_loader_core.v servant/jtag_user1_word_loader_ram.v servant/jtag_user1_word_loader_ip.v` elaboration 通过。
- 集成仿真：`script/test_tangnano4k_jtag_word_loader_system.ps1 -OutputDir build/jtag_ip_api_system_sim -ServWidth 4` 通过；Verilator 5.055 devel、WinLibs G++ 16.2.0。
- CLI 离线检查：`python script/test_tangnano4k_jtag_word_loader_cli.py`（5/5 通过）和 `python script/tangnano4k_jtag_word_loader.py --help` 通过。
- FuseSoC：`fusesoc core-info stonechs:serv:jtag_user1_word_loader:0.1.0` 能识别 core 元数据。该 core 不指定厂商 flow/tool，故不能单独生成位流。
- Tang Nano 4K：`script/build_tangnano4k_jtag_word_loader.ps1 -SourceWorkDir build\award-winning_serv_servant_1.4.0\tangnano4k -OutputDir build\jtag_ip_api_gowin_build -WithCSR 0 -ServWidth 4` 综合、P&R 和 `.fs` 生成通过，Gowin Education V1.9.11.03，器件 GW1NSR-LV4CQN48PC6/I5。P&R 有 TCK 时钟未约束 TA1132 警告。
- 本阶段未下载新位流到 FPGA，未验证重构后的 CLI 实板行为，也未验证其它厂商 JTAG PHY。
