# 架构决策与优化讨论

本文记录已确认的架构要求、待讨论语义及实现状态。记录为“已确认要求”不代表 RTL 已实现或验证。

## JTAG loader 资源优化（2026-12-01）

### 已确认要求

1. **USER2 扫描寄存器宽度可配置**
   - 将 USER2 移位寄存器宽度参数化。
   - 最小宽度和默认宽度均为 8 位，以覆盖现有 8-bit USER2 状态字。
   - 目标是普通状态读取不再固定消耗 33 位扫描寄存器资源。
   - RTL、构建参数、仿真和综合报告尚未修改或验证。

2. **RAM 控制器内部使用 word address**
   - 内部地址按 32-bit word 编址；每次成功的 RAM 读写后地址加 1 word（对应 4-byte byte-address 增量）。
   - word address 位宽可配置，默认 16 位。
   - 主机 USER1 `SET_ADDR` 字段与 Wishbone-like `o_wb_adr` 仍按 byte address 表达；控制器应保留 4-byte 对齐、`MEM_BYTES` 范围和地址可表示性检查，并将内部 word address 转回 byte address 输出。
   - RTL、边界仿真和资源收益尚未验证。

### 需要在实现前定下的接口细节

- USER2 宽度参数的最大值及合法取值范围尚未约定。现有诊断模式会通过 33-bit USER2 scan 返回扩展 trace；若要保留该功能，配置必须支持至少 33 位，且诊断配置与扫描宽度必须一致。默认 8 位时仍应确认普通 USER2 扫描只需读取 8 位。
- 16-bit word address 在 4-byte 编址下可表示 256 KiB byte address。对小于该容量的 RAM，超出 `MEM_BYTES` 的地址仍须报错；对大于该容量的 RAM，超出 word-address 参数可表示范围的地址也须报错。参数组合不合法时的处理方式待定。
- 当前主机协议没有变化：`SET_ADDR` 继续传 24-bit byte address，单次扫描继续按既有 33-bit USER1 token 定义。

### USER2 状态跨域寄存器说明

当前同步器为 `status_meta_tck[7:0]` 和 `status_sync_tck[7:0]`：每一级保存 8-bit `o_status`，共 16 FF。它把系统时钟域状态同步到 JTAG TCK 域，供 USER2 Capture/Shift 返回。此处的“16 FF”指 2 级 × 8 位，不是 16 个不同的状态信号。暂不提出删除或缩短同步器的要求；后续若优化，必须评估状态一致性和 CDC 风险。

### 当前资源基线

- 2026-12-01 Tang Nano 4K 样例综合层级报告：`jtag_loader` 201 LUT、203 FF、4 ALU；其中扫描/IP 层级累计 201 LUT、203 FF，RAM controller 子模块 101 LUT、68 FF。
- 当前样例 USER2 移位寄存器是 33 位；RAM 控制器内部保存 24-bit byte address，并以串行进位方式累加 4。
- 样例位流和报告：`build/handoff_sample_w1_rvc_27mhz/tangnano4k/`。资源优化要求尚未应用到 RTL。

### USER1 token mailbox 合并方案（讨论中）

**用户提出的方向：** SERV 处于 HOLD 时，loader 独占板上 RAM 总线，系统时钟远快于 JTAG TCK；无需让主机逐 token 等待，但若前一个 token 未被 RAM 路径取走，应记录 overflow。

**候选设计：**将现有 33-bit USER1 扫描移位寄存器同时作为唯一的待处理 token 缓冲。Update-DR 被系统域接受后，不再复制到独立 `token_mailbox`；RAM 控制器直接读取该扫描寄存器。待 token 被处理、对应 RAM 请求完成（ACK/ERR）或非 RAM 控制命令完成前，扫描寄存器内容保持不变。

**过载时的取舍：保留老帧、丢弃新帧。**老 token 若已发起 Wishbone 请求，扫描寄存器仍是 `o_wb_dat` 的来源；继续接受新帧会改写正在进行的请求数据。要丢弃老帧并接受新帧，就必须中止未完成的 CYC（风险是违反总线从设备的请求/响应约定），或另行锁存老请求的数据（重新消耗约 32-bit 数据寄存器）。因此最低资源且保持总线稳定的做法，是忙期间锁住扫描寄存器，从新帧 Capture 起整帧忽略，置位一次 `OVERFLOW`，保留老请求直到 ACK/ERR。

- 当唯一缓冲空闲时，允许下一 USER1 scan；否则忽略该帧、不覆盖当前 token，并置 sticky `OVERFLOW`。主机不等待，也不重试；忙时新 token 可能丢失，由现有 USER2 状态报告。
- 忙时丢帧应从 Capture/Shift 起保持整帧丢弃直到 Update/退出，避免总线变空闲后才开始接收一个缺少前缀的残帧；同一帧只置位一次 `OVERFLOW`。
- RAM `CYC` 必须持续到 ACK/ERR，不能因下一 scan 改写数据或地址。ACK/ERR 之前不得重新装载 TDO 数据到同一扫描寄存器。
- 单项缓冲仍需一个有效/占用状态位；目标是移除 33-bit mailbox，而不是消除 token 生命周期控制。
- `RESUME_SERV` 到达时若请求仍未完成，建议置 `OVERFLOW`、丢弃 RESUME 并保持 SERV HOLD；待 loader 空闲后主机可重试 RESUME。不能在 loader 仍驱动 RAM 总线时释放 SERV 并允许 CPU 访问共享 RAM。
- 在 27 MHz 系统时钟、2.5 MHz TCK 下，一帧 33-bit 扫描的时钟间隔约 13.2 μs（约 356 个系统时钟周期）；这说明正常 RAM 应答有较宽裕度，但不能代替 ACK/ERR 忙状态保护，也不能推广为所有 RAM/时钟配置的保证。

此方案尚未实现。后续实现应分别验证及时 ACK、延迟 ACK、无 ACK、ACK/ERR、忙时第二帧丢弃及 busy 时 RESUME；还需验证 USER1 读回 TDO 预装与 token 缓冲占用状态不会互相覆盖。

### 现有 FF/LUT 再细分（2026-12-01 构建报告静态归因）

Gowin `project_syn_rsc.xml` 可直接归属到两个层级：

| 模块层级 | LUT | FF | 归属方式 |
|---|---:|---:|---|
| `system_clock_sampler.loader_ip` 自身 | 100 | 135 | 层级综合报告直接值；包含扫描、同步器、USER2 和控制状态 |
| `ram_controller` | 101 | 68 | 层级综合报告直接值 |
| loader 合计 | 201 | 203 | 两个模块合计；另有 4 ALU 归入 RAM controller |

RAM controller 的 68 FF 可按当前映射归因：24-bit byte address（24）、地址有效标志（1）、串行递增状态 `increment_active/increment_bit/increment_carry`（7）、Wishbone pending（1）、读数据（32）、地址/总线错误/overflow 单周期标志（3），合计 68。`o_read_data_toggle` 和 `o_write_done` 在当前集成中未连接，映射时被优化掉。

扫描/IP 前端的当前 RTL 状态位宽约 137 bit，综合报告映射为 135 FF（综合器消掉/合并了少量冗余状态）：

- USER1 移位寄存器 33 FF；独立 token mailbox 33 FF。
- USER2 移位寄存器 33 FF；状态跨域两级寄存器 16 FF。
- USER1 系统域同步采样寄存器 11 FF；USER2 qualifier 1 FF。
- 扫描阶段、末位 pending、token valid 和 6 个 sticky/mode/hold 状态合计约 10 FF。

其中 USER2 宽度从 33 缩为 8，结构上可少 25 个移位 FF；移除 token mailbox 的理论上限为 33 FF，但需占用/丢帧控制状态，净节省量以综合为准。地址从 24-bit byte address 改为默认 16-bit word address，地址寄存器结构上少 8 FF；递增位选择器、进位及比较逻辑也随位宽变窄，LUT 节省量不能由当前层级报告精确推出。

当前 Gowin 层级报告没有进一步把 100 个前端 LUT 按同步器、扫描移位、USER2 TDO 选择和命令状态机拆分；这些逻辑都在同一 `jtag_user1_word_loader_sync_ip` 模块。若要得到更细的 LUT 归属，需要先拆 RTL 层级并重新综合，或对等价子模块做单独综合；仅凭寄存器声明无法可靠分摊 LUT。上述数字只描述当前构建，优化后的净变化尚未实测。

## 实施阶段小结（2026-12-01）

优化前基线已打 tag `pre-resource-optimization-20261201`，指向提交 `75e0712`。随后实施 USER2 参数化、RAM word address 和 USER1 单缓冲三个改动；各项说明书分别见 `USER2扫描宽度参数化功能点详细修改说明书.md`、`RAM内部字地址参数化功能点详细修改说明书.md` 和 `USER1单缓冲溢出处理功能点详细修改说明书.md`。

| 层级/总量 | 优化前 LUT/FF | 优化后 LUT/FF | 变化 |
|---|---:|---:|---:|
| 同步扫描/IP 前端 | 100 / 135 | 78 / 78 | -22 LUT / -57 FF |
| RAM controller | 101 / 68 | 46 / 53 | -55 LUT / -15 FF |
| JTAG loader 合计 | 201 / 203 | 124 / 131 | **-77 LUT / -72 FF** |
| Tang Nano 4K 整机 P&R | 804 / 461 | 736 / 389 | **-68 LUT / -72 FF** |

优化后构建参数：GW1NSR-LV4CQN48PC6/I5，SERV W=1、COMPRESS=1、CSR=0、27 MHz、JTAG 同步采样、USER2 宽度 8、word-address 宽度 16。P&R 还报告 38 ALU、9/10 BSRAM，并保留 TA1132：`tck_pad_i` 未建立时钟约束；未作时序签核、未下载位流或板测。位流 SHA-256 `3F51FDB587CFE2ACFC4FFF78546B1B16C96DC60447DE3A31351E5F4881FCE7DF`，构建与层级报告在 `build/optimization_final_w1_27mhz/tangnano4k/`。

验证：USER2 width 8 与 33（trace）定向 Verilator 回归通过；RAM word-address width 12 与 16 定向仿真通过；W=1/COMPRESS=1 系统集成仿真通过；单缓冲延迟 ACK 专项回归通过，覆盖旧写请求数据/地址稳定、busy RESUME 被丢弃、SERV 保持 HOLD、ACK 释放后旧 token 完成。Verilator/G++ 有既有公开 RAM、未连接端口和 MinGW 宏警告；未见功能测试失败。实板未测。
