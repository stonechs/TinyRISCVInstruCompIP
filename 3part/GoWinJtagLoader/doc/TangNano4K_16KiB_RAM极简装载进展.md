# Tang Nano 4K：16 KiB SERV RAM 极简 JTAG 装载进展档案

阶段定义和验收条件见 [`TangNano4K_16KiB_RAM极简装载开发计划.md`](TangNano4K_16KiB_RAM极简装载开发计划.md)。每阶段通过后追加总结、工具与命令、日志路径、验证范围、遗留事项和本地提交信息。

## 阶段 0：需求与协议冻结

- 日期：2026-11-28
- 状态：完成；协议关键项经用户确认，RTL/CLI 尚未开始。
- 需求基线：[`TangNano4K_16KiB_RAM极简装载需求.md`](TangNano4K_16KiB_RAM极简装载需求.md)。
- 协议决定：33-bit 独立 DR scan；单 token `req/ack` 跨 TCK/系统时钟域；PC 不逐 token 等待，mailbox 忙时拒收新 token并置 sticky overflow；USER1 承载数据和 RAM 原始 TDO 回读；USER2 返回 8-bit 下载状态。
- 命令编码：控制标志为 bit 32；opcode 位于 bits `[31:24]`，参数位于 `[23:0]`。`SET_ADDR` 为 24-bit byte address；WRITE/READ/HOLD/RESUME/READ_DATA_END 参数为 0。新增 `0x06 READ_DATA_END` 显式结束 READ，不改地址；WRITE 由下一条控制命令结束，不增加专用结束 token。
- RAM/映像：32-bit 对齐 word 读写；24-bit byte address 使用串行 `+4`；16 KiB 外或非对齐访问置错并拒绝；短 `.bin` 只补到 4-byte 对齐；仅逐 word 比较本次传输范围。
- 状态字：bit 0 overflow、bit 1 address error、bit 2 Wishbone error、bit 3 busy、bit 4 SERV hold、bit 5 write mode、bit 6 read mode、bit 7 保留为 0。sticky 错误在复位或新一轮被接受的 HOLD_SERV 时清除。
- SERV 语义：FPGA 复位释放后 SERV 自动运行；PC 先发 HOLD_SERV 才暂停，校验通过再发 RESUME_SERV。当前旧 JTAG RAM bridge 的 reset-hold 行为不作为新方案默认值。
- READ 时序：先 `SET_ADDR` 再 `READ`，因为 READ 立即按当前地址触发首个 RAM read；下一条 USER1 scan 预期移出 word0。随后发送 `word_count-1` 个 continuation 数据 token，最后用启用 TDO 采样的 `READ_DATA_END` 扫描移出末字并结束 READ，不改变地址。首字能否赶上下一次 Capture-DR 列入阶段 3 时序验证。
- READ_DATA_END 行为：读结束扫描同时从 TDI 移入 `0x06 READ_DATA_END` 并从 TDO 采样最后一个 word；PC 工具不能使用只输出、不采样 TDO 的 MPSSE 命令完成该扫描。WRITE 后的 USER2 检查不结束 WRITE；后续 `SET_ADDR` 会结束它。
- 提前控制行为：在 READ_DATA_END 前收到其他已接受的控制 token 会立即退出 READ 模式、停止 RAM 读取并执行新命令；PC 将本轮回读视为中止，不恢复 SERV。被 mailbox 拒收的控制 token 不改变 READ 状态，但会置 OVERFLOW。
- 目标：完整 16 KiB 装载、原始读回比较和状态检查 ≤5 秒；装载逻辑 ≤200 LUT4，资源范围以开发计划为准。
- 开发顺序：先完成 RTL 功能与仿真，阶段 5 开发 PC 下载软件，阶段 6 做基线功能板测；不在前序阶段做 LUT 优化，最终面积优化排在阶段 7。
- 验证：阶段 0 只做 Markdown 结构/空白检查，通过；当时未运行 RTL 仿真、综合/P&R 或实板测试。
- 结论/遗留：阶段 0 只冻结协议与计划。串行地址加法在连续 token 负载下是否导致 overflow、最终 LUT 与总时间需在后续阶段实际验证。
- 本地提交：未提交；当前工作树含有阶段开始前的多项其他修改，先保留并避免把无关内容混入本阶段提交。

## 阶段 1：USER1 token 接收与 CDC

- 日期：2026-11-28
- 状态：RTL、定向仿真、独立复核及 wrapper lint 完成；尚未综合、生成板级位流或实板验证。
- 新增 [`jtag_user1_word_loader_core.v`](../servant/jtag_user1_word_loader_core.v)：USER1 33-bit LSB-first 扫描移位；Update-DR 提交完整 token；TCK 保持寄存器与系统域 toggle `req/ack` 交接；系统域未确认时保留旧 token、丢弃新 token并置 sticky `OVERFLOW`。每个控制 token 结束旧数据模式并解码 SET_ADDR/WRITE/READ/HOLD/RESUME/READ_DATA_END；HOLD 使 SERV 从复位运行态进入挂起，并清 sticky 状态。USER1 与 USER2 复用同一串行扫描移位寄存器；该阶段读数据输入暂接 wrapper 的常量 0，RAM 回读在阶段 3 实现。
- 新增 [`gw_jtag_user1_word_loader.v`](../servant/gw_jtag_user1_word_loader.v)：沿用既有 GW_JTAG PHY 端口和经板测的 8 级 LUT4 TCK 延迟链，输出 token、状态和 SERV HOLD 信号；没有替换或改动已存在的块桥。
- 新增 [`jtag_user1_word_loader_tb.v`](../bench/jtag_user1_word_loader_tb.v) 及运行脚本 [`test_tangnano4k_jtag_word_loader.ps1`](../script/test_tangnano4k_jtag_word_loader.ps1)。仿真覆盖复位后默认运行、WRITE/READ/READ_DATA_END 解码、USER2 位序、单 token CDC、系统域挂起时旧 token 保持/新 token 丢弃、OVERFLOW 回读，以及接受 HOLD 后清除 overflow/address/Wishbone sticky 状态。
- 验证命令：`.\script\test_tangnano4k_jtag_word_loader.ps1`。工具：Verilator 5.055 devel (`v5.054-312-g4c8586326`)；WinLibs G++ 16.2.0；仿真通过，输出 `PASS jtag_user1_word_loader_tb: token CDC, busy drop, USER2, HOLD/RESUME`。完整控制台日志：`build/jtag_word_loader_stage1/test.log`（build 被忽略，仅本机保存）。
- 结构检查：`verilator_bin.exe --lint-only --timing -Wno-fatal -Wno-TIMESCALEMOD --top-module gw_jtag_user1_word_loader ... gw_jtag.v prim_sim.v` 通过，调用 Gowin Education V1.9.11.03 的 `GW_JTAG` 与 GW1N `prim_sim.v`；vendor 模型本身带有 deassign/assign 和缩进告警。此项仅为 lint，不是 Gowin 综合结果。
- 集成边界：`servant.core` tangnano4k fileset 已包含新 core/wrapper 源文件，但现有默认 top 仍未实例化该 wrapper；没有改变当前旧桥功能或顶层配置。阶段 2 将把 token 输出接到 SERV RAM/Wishbone 控制路径。
- 独立复核：tester 于 2026-11-28 重跑定向仿真和 Gowin wrapper lint，均通过；未改动文件。编译有 WinLibs/Verilator `STDOUT_FILENO`、`STDERR_FILENO` 宏重定义警告，不影响仿真结果。
- Git：阶段源文件与文档提交 `3235e44`（`Implement minimal JTAG word loader stage 1`）；版本归档/tag 随后完成。未纳入 `corescore_2x8k`、`ref`、`upstream`、`fordel` 或旧桥改动，不 push。

## 阶段 2：RAM 写入与 SERV 控制

- 日期：2026-11-28
- 状态：阶段 2 RTL 实现与定向验证通过；尚未 Gowin 综合/P&R、板级下载或完整 USER1 到 SERV 的全链路仿真。
- 新增 [`jtag_user1_word_loader_ram.v`](../servant/jtag_user1_word_loader_ram.v)：将 `SET_ADDR` 和 WRITE 数据 token 转为 32-bit Wishbone 写事务；地址为 24-bit byte address，以 1 bit/system-clock 串行加 4；检查 16 KiB 范围与 word 对齐；总线错误进入 USER2 sticky 错误位。
- 下游 Wishbone/串行地址路径忙时到达的数据或 SET_ADDR token 会丢弃，并通过 system-domain sticky level 同步置 USER2 `OVERFLOW`；不会误报为地址错误。24-bit increment 用时 22 个 system clocks；是否能支持目标主机 TCK 扫描间隔需要在后续板测验证，PC 发送端不等待 token ACK。
- 新增 [`servant_tangnano4k_word_loader.v`](../servant/servant_tangnano4k_word_loader.v)：新板级 top 串联 GW_JTAG token wrapper、Wishbone 写控制和既有 16 KiB SERV/RAM 系统；复位后 SERV 默认运行，`HOLD_SERV` 选通 loader RAM 端口并挂起 CPU，`RESUME_SERV` 释放 CPU。TangNano4K target 默认 top 已切换为该新 top。
- 移除了旧帧式 USER1/CRC bridge RTL、对应旧 Tang Nano 4K bridge top 和仅用于构建/运行该旧桥的脚本；通用 SERV/RAM 系统模块保留并继续供新方案使用。历史源码仍可从旧 Git 提交恢复。
- 仿真命令：`script/test_tangnano4k_jtag_word_loader_ram.ps1`。Verilator 5.055 devel、WinLibs G++ 16.2.0。实际例化 `servant_ram`，连续写入、`+4`、首末地址、越界/未对齐拒绝和忙时 token 丢弃均通过；日志 `build/jtag_word_loader_stage2/test.log`。
- 回归：`script\test_tangnano4k_jtag_word_loader.ps1` 通过，覆盖 system-domain overflow 经同步后显示于 USER2、HOLD 清除和 RESUME。Gowin wrapper 及新 SoC top Verilator lint 通过；lint 仅有 Gowin `prim_sim.v` 自带的宽度告警。未做 Gowin 综合、P&R 或实板验证。
- Git：实现与阶段记录提交 `e12610e`；`v0.0.38` 源码归档提交 `ead6f23`，tag 指向该归档。未 push。

## 阶段 3：USER1 原始读回

- 日期：2026-11-28
- 状态：基础 USER1 RAM 读回实现、集成定向仿真和结构 lint 通过；未做 Gowin 综合/P&R 或实板验证。
- `jtag_user1_word_loader_ram.v` 增加 READ Wishbone 周期：`READ` 控制 token 按当前地址启动首读；READ 模式中的数据 continuation token 启动后续 word 读取；每次成功读后沿用 24-bit 串行 `+4`。`READ_DATA_END` 不请求新 RAM 访问，因此它所在扫描的 TDO 捕获返回已预取的末字，并结束读模式。
- `jtag_user1_word_loader_core.v` 在 USER1 Capture-DR 直接将 RAM 同步读数据载入共用 33-bit 扫描寄存器，移位时由 TDO LSB-first 输出；USER2 继续复用此扫描寄存器回传状态。RAM 数据经稳定总线值跨到 TCK 域：Wishbone 读完成后数据保持，直到后续 token 启动下一次读取。USER2 BUSY 同时反映 token mailbox 与 Wishbone/地址递增工作状态。
- 顶层将 SERV RAM Wishbone `rdt` 接到 TDO 捕获输入，并接入读写 BUSY。没有增加 USER1→TCK 数据 FIFO，也没有插入额外 dummy scan；端到端时序在本阶段集成仿真覆盖。
- 新增 [`jtag_user1_word_loader_read_tb.v`](../bench/jtag_user1_word_loader_read_tb.v) 和 [`test_tangnano4k_jtag_word_loader_read.ps1`](../script/test_tangnano4k_jtag_word_loader_read.ps1)。集成真实 `servant_ram`，先经 USER1 token 写入两个已知字，再测试两字连续读回、`READ_DATA_END` 取末字、单字读回及 END 不触发额外读。日志：`build/jtag_word_loader_stage3_read_retry/test.log`；Verilator 5.055 devel、WinLibs G++ 16.2.0；输出 `PASS jtag_user1_word_loader_read_tb: USER1 TDO CDC, continuation, end, N=1`。
- 额外回归：`script/test_tangnano4k_jtag_word_loader_ram.ps1 -OutputDir build/jtag_word_loader_stage3_ram_regression` 通过；`script/test_tangnano4k_jtag_word_loader.ps1 -OutputDir build/jtag_word_loader_stage3_core_regression` 通过。日志均保存在各自 `build/jtag_word_loader_stage3_*` 目录。
- 新 Tang Nano 4K SoC top 的 `verilator_bin.exe --lint-only --top-module servant_tangnano4k_word_loader ...` 通过，工具 Verilator 5.055 devel，使用本地 Gowin Education V1.9.11.03 `GW_JTAG`/GW1N `prim_sim.v` 模型；详细输出在 `build/jtag_word_loader_stage3_lint.log`。告警来自 Gowin 原语模型的弃用、宽度及延迟语法。该项为结构 lint，不代表综合、时序或板级兼容性。
- 验证范围与遗留：通过的是两字已知模式及 N=1 的定向仿真；随机地址/数据、短映像覆盖、控制命令中断读模式等仍需阶段 4/5 扩展。尚无面积、速率或实板结论。
- 阶段发现：仿真驱动曾在系统时钟上升沿开始扫描，使 TDO 首位采样早于 Capture-DR；统一将 scan start 同步到 TCK 下降沿后，读回位序测试通过。这是 testbench 驱动边界问题，未改变已冻结的 33-bit JTAG 协议。
- Git：阶段实现提交 `a6f260a`；v0.0.40 源码 ZIP 归档提交 `ffa8c10`，tag `v0.0.40`，未 push。

### 阶段 3 补充：JTAG 装载资源初测

- 日期：2026-11-28
- 为回应阶段结束后的资源统计请求，按 v0.0.40 阶段 3 RTL 对 Tang Nano 4K 顶层进行一次 Gowin 综合/P&R；本次是资源测量补充，不是阶段 7 面积优化。
- 资源报告：完整 JTAG 装载相关逻辑 **221 LUT、222 FF、4 ALU**。分项为扫描 core+TCK 延迟链 61 LUT/130 FF；loader Wishbone/地址控制 103 LUT/92 FF/4 ALU；共享 RAM 的 CPU/loader 选择 mux 57 LUT。`GW_JTAG` 专用 PHY 没有被层级报告计入 LUT/FF。按需求对完整装载路径的 200 LUT 目标还差 21 LUT。
- 全设计 P&R 资源：601 LUT、76 ALU、519 FF、9/10 BSRAM（8 SP + 1 SDPB）。层级综合总计显示 604 LUT，和 P&R 有 3 LUT 映射差异；报告分别标明来源，未把全设计值误作 JTAG 开销。
- 首次按常规 Gowin 工程构建失败：FuseSoC Tcl 未加入 Gowin 的 `gw_jtag.v`，报 `RP0008`。将工程复制到独立 `build/serv_gw_jtag_word_loader_stage3_resource/`，补上 Gowin 安装自带 primitive 文件并设置 `set_option -use_jtag_as_gpio 0` 后，综合、P&R、位流生成通过；未改源 RTL，未板测。
- 报告路径：[`TangNano4K_极简JTAG装载资源初测.md`](TangNano4K_极简JTAG装载资源初测.md)；日志、综合层级 XML、P&R 文本报告均保存在上述 ignored `build/` 工程下。
- 时序限制：P&R 对 `tck_pad_i` 与 `delayed_tck[8]` 报 `TA1132`（时钟未创建约束），所以本次不作 TCK 时序签核结论。阶段 7 面积优化尚未开展。

## 阶段 4：SERV/RAM 全链路功能仿真

- 日期：2026-11-28
- 新增 [`jtag_user1_word_loader_system_tb.v`](../bench/jtag_user1_word_loader_system_tb.v) 与 [`test_tangnano4k_jtag_word_loader_system.ps1`](../script/test_tangnano4k_jtag_word_loader_system.ps1)。测试把 USER1 core、33-bit token CDC、RAM/Wishbone controller 和真实 `servant_jtag_ram_system`/SERV/16 KiB `servant_ram` 接在一起；驱动器从 Capture/Shift/Update 层向 core 发送扫描数据，并采样 TDO/USER2。
- 仿真确认外部复位释放后 SERV 自动运行；HOLD_SERV 使 CPU reset/loader ownership 生效；通过 JTAG token 写入替换程序、读取回全部指令并逐 word 比较；RESUME_SERV 后 CPU 执行新程序，GPIO 从 1 变为 0。
- 读写测试覆盖 5-word 程序、8-word 固定种子的伪随机数据、地址 `0x3FFC` 首末边界与 N=1 `READ_DATA_END`；监测 READ_DATA_END 没有多发 RAM read。还覆盖 USER2 对未对齐 `0x1` 和越界 `0x4000` READ 的地址错误回报、HOLD 清错误、接受新控制 token 中止 READ 后 continuation 数据不再写 RAM。
- 新系统级仿真命令：`script/test_tangnano4k_jtag_word_loader_system.ps1`。Verilator 5.055 devel、WinLibs G++ 16.2.0；结果 `PASS jtag_user1_word_loader_system_tb: SERV boot/HOLD, random RAM write/read, boundary errors, USER2, abort, RESUME`。日志：`build/jtag_word_loader_stage4_system/test.log`。
- 分层回归亦通过：`script/test_tangnano4k_jtag_word_loader.ps1 -OutputDir build/jtag_word_loader_stage4_core_regression`、`script/test_tangnano4k_jtag_word_loader_ram.ps1 -OutputDir build/jtag_word_loader_stage4_ram_regression`、`script/test_tangnano4k_jtag_word_loader_read.ps1 -OutputDir build/jtag_word_loader_stage4_read_regression`。各日志保存在对应 ignored `build/` 目录。
- 协议时序摘要：`SET_ADDR → READ` 先触发 word0；下一次 USER1 scan 从 TDO 移出 word0 并通过 TDI 提交 continuation 请求 word1；逐 word 继续；`READ_DATA_END` 的 TDO 移出末字并通过 TDI 结束读模式；USER2 独立读取状态；只有数据/状态检查通过后才发送 `RESUME_SERV`。写操作为 `HOLD_SERV → SET_ADDR → WRITE → N 个数据 token → 校验/状态检查 → RESUME_SERV`。主机不逐 token 等 ACK，扫描间隔若导致内部繁忙则依赖 USER2 OVERFLOW 检出。
- 仿真边界：Gowin 提供的 `GW_JTAG` 是 `syn_black_box`，没有可直接运行的 TAP 行为模型；本测试从 PHY 后的 core Capture/Shift/Update 信号驱动，因此验证了 core/TDO 位序、CDC、Wishbone、RAM 和 SERV 执行，但不模拟 BL702、GW_JTAG TAP/IR 选择、PLL 或板级时序。PHY 的 Gowin lint/综合已单独记录；物理扫描和速度仍需阶段 6 板测验证。
- 独立 tester 使用 Verilator 5.055 devel / MinGW G++ 16.2.0 重跑系统集成仿真并通过；日志位于 `build/jtag_word_loader_stage4_tester_review/test.log`。编译告警仅包括 SERV 既有 `PINMISSING`、RAM 可见内存 `UNOPTPUBLIC` 和 Verilator/MinGW 头文件警告。
- 本阶段没有 RTL 改动、面积优化、Gowin 综合/P&R 或实板测试；stage3 资源数据仍为阶段 3 结束后的补充初测。TAP/BL702 的物理扫描和 TCK 实板吞吐留待阶段 6。
- Git：阶段 4 testbench、运行脚本和记录提交 `339f01e`；版本准备提交及源码归档 tag 随后完成，未 push。

## 阶段 5：PC D2XX/MPSSE CLI 离线实现

- 日期：2026-11-28
- 新增 [`tangnano4k_jtag_word_loader.py`](../script/tangnano4k_jtag_word_loader.py)：接收 1–16 KiB 原始 `.bin`，只补零到 4-byte 对齐；使用每 token 独立的 33-bit USER1 DR scan；按不超过约 3.5 KiB 的 MPSSE 命令批次组织 USB 写入，不逐 token 等待 PC/FPGA 应答。
- CLI 流程为 `HOLD_SERV → SET_ADDR(0) → WRITE → 数据 tokens → USER2 状态检查 → SET_ADDR(0) → READ → N−1 continuation → READ_DATA_END → USER1 TDO 逐 word 比较 → USER2 状态检查 → RESUME_SERV`。只有读回一致、BUSY/错误位清零且 SERV 仍挂起时才恢复；出错路径不发送 RESUME。默认日志位于 `build/jtag_word_loader_cli_logs/`。
- TDO 采样根据既有 BL702 扫描读回采用的 7-bit 输入/输出加最终位采样编码，组合成 32-bit word。**离线解包尚未证明新 loader 位流下的真实 33-bit 返回字节布局**；连续批量扫描的实际溢出与吞吐也需实板确认。
- 新增 [`test_tangnano4k_jtag_word_loader_cli.py`](../script/test_tangnano4k_jtag_word_loader_cli.py)，检查空/超长文件拒绝、奇数长度 4-byte 对齐、33-bit token 字段及 LSB-first MPSSE 字节、读回字节组解码、`READ_DATA_END` 和 USER2 错误位。命令：`python script/test_tangnano4k_jtag_word_loader_cli.py`、`python -m py_compile script/tangnano4k_jtag_word_loader.py script/test_tangnano4k_jtag_word_loader_cli.py`、`python script/tangnano4k_jtag_word_loader.py --help`；离线测试通过。
- 未操作板卡；没有进行新位流下载、速度/过载实测、综合或 P&R。复现命令和限制见开发计划“阶段 5 CLI 使用方式”。
- Git：阶段 5 实现提交 `993ed0d`；本阶段验证通过后创建 `v0.0.43` 源码归档/tag。未 push。

## 阶段 6：Tang Nano 4K 实板下载与读回验收

- 日期：2026-11-29
- 新增 [`build_tangnano4k_jtag_word_loader.ps1`](../script/build_tangnano4k_jtag_word_loader.ps1)，从已有 Gowin 工程模板复制到独立 `build/` 目录，替换当前 USER1 loader RTL 并调用板载 Gowin `GW_JTAG` 原语，完成综合、P&R 和 FS 生成。若旧模板不存在，脚本会运行 FuseSoC 重新生成；脚本拒绝覆盖已存在构建目录。
- 新增 [`test_tangnano4k_jtag_word_loader_board.ps1`](../script/test_tangnano4k_jtag_word_loader_board.ps1)，脚本化完成 Programmer Operation 4（SRAM Program and Verify，不写 Flash）、生成确定性 16 KiB 映像、执行 D2XX/MPSSE CLI 写入、USER2 状态检查、逐 word 回读比较和 RESUME，并分别保存 Programmer/CLI 日志。
- 实板调试期间修正三个问题：CLI 轮询 USER2 后显式切回 USER1；`Update-DR` 以边沿提交，避免 Gowin TAP qualifier 为高期间重复提交；USER1/USER2 各用独立扫描寄存器。关键的读回修正是把 `loader_ram.o_read_data` 接到 TDO 输入：此值在 Wishbone ACK 时锁存，并保持到下一次读，而不是直接使用 RAM 自由运行的 `loader_rdt` 输出。
- 最终板测位流：Gowin Education V1.9.11.03，GW1NSR-LV4CQN48PC6/I5，配置 JTAG 专用模式 `JTAGAsRegularIO=OFF`；User Code `0x000067A8`，FS SHA-256 `E2AF6F79475553AB5A482D004EA58639331213A654F6DC977F113C43B50DEFAE`。板上测试只下载 FPGA SRAM，未写 Flash。
- 满容量验收映像为 16,384 字节、4,096 words。五次实板读回均逐字节匹配，`HOLD_USER2=0x10`、`WRITE_USER2=0x30`、`READBACK_USER2=0x10`、`RESUME_USER2=0x00`；耗时分别为 1.435、1.372、1.440、1.439、1.430 秒，均低于 5 秒目标。最后一次还验证了从 FuseSoC 重新生成工程模板的构建后备路径。复现入口：`.\script\test_tangnano4k_jtag_word_loader_board.ps1`。日志位于 ignored `build/jtag_word_loader_cli_logs/`，包括 `board-load-20261129-000628.log` 和 `board-load-20261129-001055.log`。
- RTL 回归通过：`test_tangnano4k_jtag_word_loader_system.ps1`（SERV 启停、Wishbone、RAM、USER2、边界错误和程序执行）、core CDC、RAM controller、readback 仿真；CLI 离线 5 项 unittest 及 py_compile 通过。Gowin 综合/P&R/位流生成通过。仿真工具为 Verilator 5.055 devel、WinLibs G++ 16.2.0。
- 当前阶段实现版本的 Gowin P&R 资源：全设计 **702 LUT4、76 ALU、554 FF、9/10 BSRAM**。综合层级报告的 JTAG 装载分项为：GW_JTAG/TCK wrapper **8 LUT**，USER1/USER2 CDC 与扫描 core **86 LUT、132 FF**，Wishbone/地址/读写控制 **140 LUT、125 FF、4 ALU**；JTAG 下载相关共 **234 LUT、257 FF、4 ALU**。全设计综合层级统计为 705 LUT，P&R 映射后为 702 LUT。报告源文件：`build/serv_gw_jtag_word_loader_stage6_latched_dual/tangnano4k/impl/gwsynthesis/project_syn_rsc.xml` 和 `impl/pnr/project.rpt.txt`。
- P&R 仍报告 `tck_pad_i` 与延迟后 fabric TCK 未建立时钟约束（TA1132）；因此满容量板测证明功能和速度，不等于 TCK 时序签核。JTAG 资源压缩到 200 LUT 的阶段仍待后续优化，本阶段优先完成并验证功能。
- Git：阶段实现提交 `a727d7f`；版本 `v0.0.44` 源码快照和 tag 随后归档；未 push。

## 阶段 7：最终 LUT 优化与复验

- 日期：2026-11-29
- 起始版本：v0.0.44 / `c6c76df`；本阶段改动文件为 USER1 loader core/RAM controller 与两个读回集成 testbench。构建及测试的生成物保留在 ignored `build/`，不纳入源码提交。
- 优化方法：在 token mailbox 保持稳定、直到 Wishbone 访问和 24-bit 串行地址 `+4` 完成的条件下，RAM controller 直接使用 mailbox 的地址/数据，不再复制 32-bit Wishbone 地址、数据和写标志寄存器。增加一次 `token_dispatched_sys` 控制，避免控制/数据 token 在 mailbox 等待期间被重复执行。
- 最终资源（Gowin Education V1.9.11.03，GW1NSR-LV4CQN48PC6/I5）：USER1/USER2 core **92 LUT、133 FF**；JTAG wrapper/TCK 延迟链 **8 LUT**；Wishbone/地址/读写 controller **101 LUT、68 FF、4 ALU**。JTAG 装载逻辑总计 **201 LUT、201 FF、4 ALU**，相对阶段 6 的 234 LUT/257 FF 减少 33 LUT、56 FF。200 LUT 目标尚差 1 LUT。`GW_JTAG` PHY 不计入 fabric LUT。
- 全设计 P&R 报告：**639 LUT + 76 ALU、498 FF、9/10 BSRAM**（Logic 总资源 715）。综合层级 XML 总 LUT 统计与 P&R 映射统计口径不同；loader 分项采用 `project_syn_rsc.xml` 层级值，全芯片值采用 P&R 文本报告值。
- 复现命令：`script/build_tangnano4k_jtag_word_loader.ps1 -OutputDir build/serv_gw_jtag_word_loader_stage7_final_201/tangnano4k`。结果文件 `build/serv_gw_jtag_word_loader_stage7_final_201/tangnano4k/impl/gwsynthesis/project_syn_rsc.xml`、`impl/pnr/project.rpt.txt`、`impl/pnr/project.fs`；位流 SHA-256 `6FDD0722BD6FA7C28CC697CE7706D1D3BFE738CDA536544B6BC3039271EB9742`。P&R 对 `tck_pad_i` 和 `jtag_loader/delayed_tck[8]` 仍报 TA1132（未创建时钟约束），不构成 TCK 时序签核。
- RTL 验证：core CDC/USER2/HOLD 仿真通过；RAM 写读、串行 `+4`、范围/对齐及 overflow 仿真通过；USER1 读回 continuation/READ_DATA_END/N=1 仿真通过；SERV 系统集成启动、挂起、RAM 读写、错误状态及恢复执行仿真通过。CLI 离线 5 项 unittest 全部通过。工具为 Verilator 5.055 devel (`v5.054-312-g4c8586326`)、WinLibs G++ 16.2.0、Python 3。
- testbench 修正：read testbench 起初将未锁存的 RAM `wb_rdt` 连接为 TDO 输入，出现 word0/word1 错位；改为实际顶层使用的 Wishbone ACK 后保持的 `read_data` 后，读回仿真通过。系统 testbench 同样接锁存值，以匹配生产顶层读回路径。此修正不改变 RTL 接口或协议。
- 实板复验：`.\script\test_tangnano4k_jtag_word_loader_board.ps1 -Bitstream build\serv_gw_jtag_word_loader_stage7_final_201\tangnano4k\impl\pnr\project.fs`，SRAM Program and Verify 后在板载 16 KiB RAM 写入 4096 words 并逐字节回读一致；USER2 依次返回 HOLD `0x10`、WRITE `0x30`、READBACK `0x10`、RESUME `0x00`。本轮传输总耗时 **1.511 秒**。完整日志 `build/jtag_word_loader_cli_logs/board-load-20261129-003940.log`，Programmer 日志 `board-program-20261129-003940.log`；只编程 FPGA 配置 SRAM 和用户 RAM，未写 Flash。Board Programmer 显示 IDCODE 对应 GW1NSR-4C、User Code `0x00004446`。
- 未采用实验：将 USER2 scan shift register 从 33 bit 缩为 8 bit，虽然层级统计降到约 179 loader LUT，但新位流实板验收在 HOLD 状态读回 `USER2=0x00`，故恢复 33-bit USER2 shift register。将 BUSY 状态 bit 简化为单独的 token-busy 也得到 198 LUT 的综合结果，但两次 HOLD 板测失败；恢复双域 busy 表达后取得上述可复现的 201 LUT 通过版本。失败实验位流和日志仅留在 ignored `build/`，不作为交付成果。
- 验收结论：阶段 7 的功能和吞吐复验通过，面积目标以 201 LUT 未完全达成；没有通过改变状态回读行为来换取更小数字。后续可单独继续寻找至少 1 LUT 的可靠优化。完成当前归档后进入阶段 8。

### 阶段 7 资源数字更正（2026-11-29）

- 经用户询问后重新核对最终综合层级文件 `build/serv_gw_jtag_word_loader_stage7_final_201/tangnano4k/impl/gwsynthesis/project_syn_rsc.xml`：loader core 为 **133 FF**，RAM/Wishbone controller 为 **68 FF**，相加 **201 FF**；之前阶段总结中的 131/199 FF 是统计错误。v0.0.45 发布说明沿用了该旧合计，本版更正为 201 FF。
- 全设计 498 FF 分布：JTAG core 133、JTAG RAM controller 68、SERV/system 子树 289、顶层本地寄存器 8。4 个 JTAG loader ALU 全部位于 RAM/address controller 层；全芯片 P&R 76 ALU，与综合层级汇总 71 ALU 的口径不同。
- 生成可用 Gowin IDE 打开的工程 [`servant_tangnano4k_word_loader.gprj`](../build/serv_gw_jtag_word_loader_stage7_final_201/tangnano4k/servant_tangnano4k_word_loader.gprj)。它指向最终阶段的拷贝源码树，top 为 `servant_tangnano4k_word_loader`，包含 34 个 HDL 文件以及 CST/SDC 两个约束文件；已检查所有 36 个路径存在。原 `gowin_ide/servant_tangnano4k/servant_tangnano4k.gprj` 是旧 `servant_tangnano4k` top，不应用于查看 word-loader 资源。

## 阶段 8：整理为可复用 JTAG 加载 IP

- 日期：2026-11-29
- 目标：明确对外 HDL 接口、Gowin TAP 适配边界和 PC CLI 用法，使 loader 可从 Tang Nano 4K 板级 top 中独立复用。
- RTL 变更：新增无厂商依赖的 `jtag_user1_word_loader_ip` 顶层，组合现有扫描 core 与 RAM/Wishbone controller；将 `gw_jtag_user1_word_loader` 调整为 Gowin `GW_JTAG` 适配封装，对外提供完整 RAM master、SERV hold 和状态接口；Tang Nano 4K top 改用该封装，不再手工暴露 token/mailbox 内部信号。根目录新增 `jtag_user1_word_loader.core`，`servant.core` 和 Gowin 工程生成脚本也加入通用顶层源码。
- 文档：新增 [`JTAG极简加载IP接口与使用说明.md`](JTAG极简加载IP接口与使用说明.md)，说明两种顶层端口、TAP qualifiers、CYC-only Wishbone-like 应答时序、SERV/RAM 集成责任、33-bit token 和 USER2 状态、Tang Nano 4K CLI 命令及跨板复用限制；项目索引已加入入口。
- 示例补充：新增 `examples/jtag_user1_word_loader_ip_example.v`，可独立编译，展示 vendor-neutral TAP 输入、RAM master 端口映射及将 `o_serv_hold` 合并到 SERV reset；更完整的 Gowin/Tang Nano 4K 连接例为 `servant/servant_tangnano4k_word_loader.v`。
- 仿真：`script/test_tangnano4k_jtag_word_loader_system.ps1 -OutputDir build/jtag_ip_api_system_sim -ServWidth 4` 通过。覆盖 SERV boot/HOLD、RAM 随机写读、范围错误、USER2、读模式中断和 RESUME；Verilator 5.055 devel、WinLibs G++ 16.2.0。日志与生成文件保留于 ignored `build/jtag_ip_api_system_sim/`。
- PC CLI：`python script/test_tangnano4k_jtag_word_loader_cli.py` 五项离线测试通过；`python script/tangnano4k_jtag_word_loader.py --help` 输出参数正常。未连接板卡执行本阶段 CLI。
- 工程：`fusesoc core-info stonechs:serv:jtag_user1_word_loader:0.1.0` 可识别新增 core。该 core 是 RTL/IP dependency，不声明独立 FPGA flow/tool；集成方需从 SoC 工程调用其 RTL。Tang Nano 4K Gowin 综合、P&R 和位流生成通过，输出 `build/jtag_ip_api_gowin_build/impl/pnr/project.fs`，SHA-256 `FBFCACDB4827516F035B2FEBB0322ACC4CB296980BC66487A420C427254A3CE7`。本次没有下载该位流或做实板验证。
- P&R 仍出现 TA1132：`tck_pad_i` 和 `jtag_loader/delayed_tck[8]` 被识别为时钟但没有创建时钟约束。Gowin 封装保留当前板级已用的 8 级 LUT TCK 延迟链；这只是现有板卡适配，不能作为跨厂商/跨板时序保证。
- 复用限制：通用 `jtag_user1_word_loader_ip` 不包含 TAP/IR primitive 或引脚电气适配；其它 FPGA 须提供等效 DR qualifiers 并验证 TDI/TCK/TDO 时序。主机 CLI 的 D2XX/MPSSE 层也仍依赖 Tang Nano 4K 的 BL702/FTDI 行为，移植其它 USB-JTAG 控制器需实现对应物理传输层。
- 验收结论：对外 RTL 接口、独立 FuseSoC core 元数据、板级 Gowin 封装和 PC CLI 用法已文档化；集成仿真、CLI 离线检查、Gowin P&R 均通过。**跨 FPGA PHY 复用和本阶段重构后的实板 CLI 尚未验证**。
- Example 补充提交：`4583309`（Icarus elaboration 通过）；源码快照 `dist/v0.0.51/FPGASERV-v0.0.51-source.zip`，SHA-256 `5D7CD514C132C93E5C741E002B45702B4DCD885AF5E57D9CDEEF9C2AD6F51D32`；本地 tag `v0.0.51` 指向归档/元数据提交，未 push。
- Git/版本归档：功能提交 `ac67266`；版本 v0.0.50 源码快照 `dist/v0.0.50/FPGASERV-v0.0.50-source.zip`，SHA-256 `FBA3C3CE8C455058BDEF7B8FB256239F7E165909AD776272451BEAF97C4743D0`；本地 tag `v0.0.50` 指向版本归档/元数据提交，未 push。
