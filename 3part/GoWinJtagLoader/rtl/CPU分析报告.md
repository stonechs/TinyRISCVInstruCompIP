# SERV CPU RTL 分析报告

## 1. 范围与结论

本报告分析仓库 rtl/ 中由 serv.core 纳入 core fileset 的 CPU RTL，重点覆盖 serv_top、位串行执行控制、译码、寄存器文件接口、总线及可选扩展。serv_synth_wrapper.v 是面向 OpenLane 的综合壳，也一并说明。servant/ 的 SoC、板级顶层、FuseSoC 软件和仿真环境不属于本报告核心范围。

SERV 是 RV32 CPU，但默认 W=1：运算数据按位串行推进，一条 32 位指令通常需要多个时钟完成；它不等同于一个 32 位并行 ALU 的传统单周期核。RTL 同时保留 W=4 的 QERV 数据通路分支。面积、吞吐、时序等结论不能只从 RTL 推断，需在指定参数、工具和目标工艺下综合测量。

## 2. 层次与数据流

```mermaid
flowchart LR
  BUSI[指令总线] --> AL[可选 serv_aligner]
  AL --> CD[可选 serv_compdec]
  CD --> TOP[serv_top]
  TOP <--> RFIF[serv_rf_if]
  RFIF <--> RFAD[serv_rf_ram_if]
  RFAD <--> RFM[serv_rf_ram 或外部 RF]
  TOP --> DBUS[数据总线 / 扩展单元]
  TOP --> STATE[serv_state]
  STATE --> DEC[serv_decode]
  DEC --> IMM[serv_immdec]
  TOP --> ALU[serv_alu]
  TOP --> BR[serv_bufreg / serv_bufreg2]
  TOP --> CTRL[serv_ctrl]
  TOP --> MEM[serv_mem_if]
  TOP --> CSR[可选 serv_csr]
```

### 顶层选择

- serv_top 是处理器主体，但把寄存器存储留给外部实现。它暴露两路读、两路写的串行 RF 接口，以及 instruction/data bus、timer IRQ、扩展接口。
- serv_rf_top 将 serv_top 与默认 serv_rf_ram_if、serv_rf_ram 组合，适合直接实例化。若目标芯片要用专用 SRAM 或共享存储器，可从 serv_top 接入自定义 RF。
- serv_synth_wrapper 为 OpenLane 暴露存储器宏接口，并实例化 serv_top。当前 wrapper 固定 RESET_PC=0、MDU=0，不能据此推断通用核所有参数都已暴露。

## 3. 指令生命周期与时序组织

serv_state 不采用常见的多级流水线，而是用“取指 + 指令位计数 + 必要时分两阶段”的控制方式管理一条指令。源码把 0–31 计数拆成 o_cnt[4:2] 和四位循环移位计数 cnt_r（W=1），并从若干计数点产生 cnt0/1/2/3/7/11/12 等使能。这样可以按正在处理的位选择立即数位、RF 位、ALU carry 和 PC 更新位。

1. **取指**：o_ibus_cyc 拉高，收到 i_ibus_ack 后锁存指令译码字段与立即数/寄存器地址；同时发起 RF 读取。
2. **初始化阶段**：两阶段操作（如访存、跳转/分支、移位、比较相关路径）先将源操作数、立即数或有效地址写入串行缓冲寄存器。条件分支的比较结果在此阶段决定是否跳转。
3. **执行/访存/第二阶段**：串行 ALU 或缓冲器逐位工作。load/store 在地址准备完成且没有对齐异常时发起 dbus 请求，等 i_dbus_ack 后读回数据或完成写操作；移位依赖移位量计数完成条件。
4. **提交与下一 PC**：RF 写请求/写使能按位提交结果；serv_ctrl 串行更新 PC。完成后状态机重新发起取指。

总线协议是简化的 cyc/ack 请求响应信号组合：CPU提供地址、读写方向、写数据和字节选择，等待外部 ack。CPU RTL没有指定具体互连仲裁、RAM时延或设备语义；这些由上层集成决定。

## 4. 模块职责

| 文件 | 职责与实现要点 |
|---|---|
| serv_top.v | 结构顶层；连接状态机、译码、ALU、RF、CSR、总线及可选压缩/对齐/扩展路径。对外的 dbus_rdt/dbus_ack 在 MDU 配置下可从外部扩展单元选择。 |
| serv_state.v | 指令生命周期与计数控制；管理取指、两阶段初始化、RF 请求、dbus/ibus 周期、分支判定与 trap 同步。MDU=1 时对外产生 o_mdu_valid 并等待扩展 ready。 |
| serv_decode.v | 从 opcode/funct3/部分指令位生成内部控制信号。PRE_REGISTER=1 时先寄存少量编码字段再组合译码；为 0 时寄存译码结果。 |
| serv_immdec.v | 重排指令中分散的立即数位，并逐位送出；还产生 rd/rs1/rs2 地址。W=1 支持共享立即数与 RF 地址寄存器，W=4 有独立多 lane 逻辑。 |
| serv_alu.v | 串行加减法、比较及布尔运算；carry 状态跨位保存。布尔操作覆盖 XOR、清零（供移位路径组合）、OR、AND；比较结果用于分支和 SLT 类结果。 |
| serv_bufreg.v | 保存/移位 rs1、立即数、有效地址或分支偏移；输出串行数据与对齐到 4 字节边界的并行 dbus 地址，并保留地址低两位供对齐判断。 |
| serv_bufreg2.v | 32 位数据暂存资源复用：store 数据移位定位、load 总线数据装载与串行读出、移位操作的移位量/倒计数、扩展接口 rs2 数据。 |
| serv_ctrl.v | PC 保存与串行更新；处理顺序 PC（普通指令 +4、压缩指令 +2）、相对/绝对跳转、trap/mret 目标，以及 LUI/AUIPC/JAL 写回值。 |
| serv_mem_if.v | 生成 4-bit 字节选通；根据 byte/half/word 和地址低位检测 misalignment；为较窄 load 做符号扩展。 |
| serv_rf_if.v | RF 抽象边界；选择 rd 数据来源，安排寄存器地址/读写使能；WITH_CSR 时把 4 个软件 CSR 槽映射在 GPR 之后，并负责 trap 时 mepc/mtval 写入路由。 |
| serv_rf_ram_if.v | 将按位 RF 请求适配到可配置宽度 RAM 接口；聚合/拆分多个位周期，管理地址、读写触发和 ready。 |
| serv_rf_ram.v | 简单同步读写的数组式 RF。可选 SERV_CLEAR_RAM 初始化为零；读 x0 时输出门控为 0。 |
| serv_csr.v | 实现所需的 machine 状态与定时器中断/异常逻辑，包括有限的 mstatus、mie、mcause 状态；不是完整通用 CSR 文件。其他软件可见 CSR 通常通过 RF 槽实现。 |
| serv_aligner.v | ALIGN=1 时处理 PC 位 1 不为零的 32 位取指重组：缓存半字并安排额外取指事务。 |
| serv_compdec.v | COMPRESSED=1 时将部分 RV32C 编码展开为 RV32I 等价指令，并输出是否压缩的标志供 PC 步长选择。 |
| serv_debug.v | DEBUG=1 时提供仿真观察与可选 RISCV Formal RVFI 信号生成；不在普通执行数据通路中承担指令功能。 |
| serv_synth_wrapper.v | OpenLane 综合入口，将核和 RF 适配器包装为外部 SRAM 端口。 |

## 5. 关键数据通路

### 5.1 ALU 与串行状态

在 W=1 下，每周期处理一个数据位。serv_alu 由 i_rs1 和 i_op_b 形成加/减结果，add_cy_r 保存前一位进位；减法通过反相 B 并注入初始进位完成。比较逻辑在流式减法中累计 equality/less-than 信息。o_rd 将 ALU结果、比较位、布尔结果与 i_buf 按译码选择组合。W=4 时数据宽度增加到四位，源码含专门生成分支，但时钟/计数控制语义也改变。

### 5.2 RF 抽象与序列化

serv_rf_if 面向逻辑位宽 W，而底层 RAM 可为 2/4/8/16/32 位等宽度（具体对外支持列表见 interface.rst 和实例参数）。serv_rf_ram_if 用计数器将连续的位串读写映射到 RAM 字宽，并通过 o_ready 与核握手。采用自定义 RF 时必须满足相同读请求、写请求、地址、数据以及 ready 时序；只看端口宽度不足以确认时序兼容。

启用 CSR 时，RF 地址空间为 32 个 GPR 后接 4 个 CSR：mscratch、mtvec、mepc、mtval。x0 的零值由 RAM 输出门控保证。serv_rf_if 的两路写入通道在 trap 与正常 rd/CSR 写入之间复用。

### 5.3 Load/store

地址由 serv_bufreg 串行累加 rs1 与立即数得到，低两位单独提供对齐和字节 lane 信息，外部地址输出按字对齐。serv_mem_if 根据访问宽度、地址低位形成 o_dbus_sel；store 数据由 serv_bufreg2 预先移到对应 lane，load 则将 32 位数据装入后选择相应字节/半字流出，最后按 signed/unsigned 规则扩展。

当前源码中 serv_mem_if.o_misalign 检查由 WITH_CSR 门控；对齐异常是否成为 trap 还受 state 的 ALIGN、两阶段操作及 WITH_CSR 配置影响。**不要把地址对齐硬件能力与支持非对齐访问混为一谈**：默认异常/无异常策略需结合具体参数和软件预期验证。

### 5.4 分支、跳转与 PC

serv_ctrl 的 PC 是 32 位寄存器，但按 W 分片更新，外部始终提供 32 位取指地址。普通 RV32 指令按 4 增长，压缩指令按 2 增长。分支/跳转偏移在 serv_bufreg 中准备；PC-relative 路径再与当前 PC 累加。启用 CSR 后 trap/mret 从 RF CSR 路径取得目标。对齐异常时 o_bad_pc 参与 mtval 路由。

### 5.5 Trap、CSR 与 IRQ

serv_state 将 ecall/ebreak、新定时器 IRQ 和同步 misalignment 状态组合成 trap 控制。serv_csr 仅实现为该核所需的状态位和异常码处理。定时器 IRQ 经过边沿检测生成 o_new_irq；在 trap 时更新 MIE/MPIE 和 mcause。serv_decode 将一部分 CSR（如 mtvec、mscratch、mepc、mtval）编码为 RF 地址，由 serv_rf_if 路由。

应以本版本 RTL 和接口说明为准检查 CSR 可读写位、异常码、非法指令行为；不能将它视为完整的 Privileged ISA 实现。

## 6. 配置开关与默认组合

| 参数/宏 | 含义 | 注意点 |
|---|---|---|
| W | 数据位串宽度：1 为 SERV，4 为 QERV | 多个模块仅显式实现 W==1 或 W==4 分支。 |
| WITH_CSR | CSR、IRQ 与异常处理开关 | 影响 RF 地址空间、trap 路径及对齐异常。 |
| RESET_STRATEGY | "MINI" 或 "NONE" | NONE 依赖上电初始化语义，不适合假设运行中可复位。 |
| RESET_PC | 复位取指地址 | serv_top 默认 0；wrapper 当前也固定 0。 |
| PRE_REGISTER | 在译码器前或译码器后寄存 | 源码注释称前置寄存面积较省、译码后寄存速度较快；实际 PPA 仍需测量。 |
| COMPRESSED | RV32C 展开器 | 影响取指处理和 PC 步长。 |
| ALIGN | 取指对齐器与对齐异常路径配置 | serv_top 默认跟随 COMPRESSED，但可单独覆盖。需同时理解 serv_aligner 与 serv_state 的该参数。 |
| MDU | 启用 M 扩展外接单元握手/译码接口 | 不会综合出乘除法器。serv_top 有外部扩展数据/ready 接口；wrapper 固定关闭。 |
| RISCV_FORMAL、DEBUG | RVFI/debug 观测 | 验证信号受宏/参数影响，不代表本身完成 ISA 验证。 |
| SERV_CLEAR_RAM | 初始化默认 RF RAM | 只影响对应 RAM 实现。 |

serv.core 的 default target 暴露一组参数，但并没有在该文件内为所有参数指定固定值；工程实际配置来自调用该 core 的目标/命令行。因此不能仅凭 serv.core 的 default target 宣称整套 SoC 采用某个特定参数组合。

## 7. 阅读和修改建议

| 修改意图 | 优先阅读 | 需要联动检查 |
|---|---|---|
| 新增/修正整数指令 | serv_decode.v、serv_immdec.v、serv_alu.v | serv_state.v 的两阶段/提交条件、RF 写回选择、指令级验证 |
| 修正 branch/jump/PC | serv_state.v、serv_ctrl.v、serv_bufreg.v | COMPRESSED/ALIGN、异常和 o_bad_pc |
| 修正 load/store | serv_decode.v、serv_bufreg*.v、serv_mem_if.v | dbus ack 时序、byte select、signedness、misalignment/trap |
| 更换 RF 或 RAM 宽度 | serv_rf_if.v、serv_rf_ram_if.v、serv_rf_ram.v | ready/读延迟/写节拍及目标存储器的同步语义 |
| 修改 CSR/IRQ | serv_csr.v、serv_rf_if.v、serv_state.v | CSR 地址映射、trap 返回、定时器 IRQ 接入、复位策略 |
| 启用压缩指令 | serv_compdec.v、serv_aligner.v、serv_ctrl.v | 压缩非法编码、跨字边界取指、异常 PC 与配置组合 |
| 接入乘除法器 | serv_top.v、serv_state.v、serv_decode.v | 外部 MDU 的 valid/ready 与数据/ack 协议；核中未实现乘除法本体 |

## 8. 需要特别核实的边界

1. **指令支持范围**：serv_decode 的 opcode 压缩译码逻辑较紧凑，具体可执行 ISA 子集应由文档和 RISCOF/指令测试确认，不能仅从文件名推断。
2. **RV32C 覆盖**：serv_compdec 对若干压缩编码进行展开；应逐条核实规范版本、保留/提示编码以及非法指令异常路径。
3. **对齐语义**：数据访问 misalignment 可能触发 trap；ALIGN 在取指重组与状态控制中都有角色。需基于目标参数跑专门用例。
4. **CSR 精简实现**：状态位、读写位和 trap 原因是面积优化后的子集，不是完整机器模式 CSR 语义。
5. **总线时序**：源码只描述 cyc/ack 类握手端点，系统总线兼容性取决于 SoC 侧转换、等待状态和仲裁。
6. **参数交叉组合**：W、WITH_CSR、COMPRESSED、ALIGN、MDU 和 reset 选择会改变硬件生成；不应假设任意组合都经过验证。

## 9. 本次检查范围

本报告依据当前 checkout 的 serv.core、rtl/*.v 源码及仓库 doc/interface.rst、doc/modules.rst 整理。**没有运行 lint、仿真、RISCOF、形式验证或综合**；因此报告不声称 RTL 当前通过这些验证，也不提供实测面积、频率、功耗或板级兼容结论。
