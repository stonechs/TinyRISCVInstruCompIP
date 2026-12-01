# Tang Nano 4K 单核 SERV JTAG RAM 装载进展档案

本档案按实施阶段追加小结。每条记录包含交付物、可复现验证、结论和本地提交。详细阶段定义见 [`TangNano4K单核SERV_JTAG_RAM装载实施计划.md`](TangNano4K单核SERV_JTAG_RAM装载实施计划.md)。

## CSR 关闭配置与 Dhrystone 测量

- 日期：2026-11-29
- 配置：`servant_tangnano4k_word_loader` 顶层默认 `WITH_CSR=0`；构建脚本 `script/build_tangnano4k_jtag_word_loader.ps1` 的 `-WithCSR` 默认值同步设为 0。底层 `servant_jtag_ram_system` 默认仍为 1，以免影响其他独立实例；该顶层显式传入配置值。
- Gowin 构建：`script/build_tangnano4k_jtag_word_loader.ps1 -OutputDir 'build\serv_gw_jtag_word_loader_nocsr_default\tangnano4k'`；Gowin Education V1.9.11.03，`GW1NSR-LV4CQN48PC6/I5`。综合、布局布线和位流生成通过；综合日志确认 `servant(with_csr=0)` 和 `serv_top(WITH_CSR=0)`。位流 SHA-256：`9901DB1F7E420F2CAABC3B055F583568150E686ED12EDF74F32FFCD133D1C784`。P&R 仍有 `tck_pad_i` 与延迟 TCK 未创建时钟约束的 TA1132 警告。
- Dhrystone 固件：Dhrystone 2.1，20,000 次，`-O3`，RV32I+Zicsr 编译；为让 PASS 标志可信，将邮箱写入移至全部标准结果自检之后。固件构建于忽略目录 `build/dhrystone_jtag_result/`，工具 xPack RISC-V GCC 15.2.0-1。
- 仿真：Verilator 5.055 全 SERV RTL，顶层实例 `servant_jtag_ram_system`，`WITH_CSR=0`、16 KiB RAM、27 MHz 时钟。通过 `o_debug_status`/邮箱监测完成标志；修正自检顺序后的结果为 `0xA0290B08`，其中 bit31 是自检通过，低 31 位为 539,560,712 个计时器周期。重复仿真得到相同邮箱数据；仿真总周期 621,220,581，含约 81,000,000 周期启动等待。
- 结果：基准计时 19.983730 秒，1,000.814 Dhrystones/s，0.569615 DMIPS，0.0210969 DMIPS/MHz。启动等待未计入基准时间。
- 验证边界：上述跑分是 RTL 仿真而非板上测量。CSR-off 基础 loader 位流此前完成过 SRAM 编程和 JTAG RAM 读回验证；本次新默认构建只完成 Gowin P&R，没有在板上读取 Dhrystone 跑分邮箱。Flash 未写入。
- 日志与中间物：Gowin 工程、报告和位流在 `build/serv_gw_jtag_word_loader_nocsr_default/tangnano4k/`；Verilator 测试台、修正后的固件副本和模拟工具在 `build/dhrystone_jtag_result/nocsr_verilator/`；最终仿真日志为 `build/dhrystone_jtag_result/nocsr_verilator/simulation-verified-20261129.log`。
- 本地提交/归档：CSR-off 源码提交 `c35d685558614d68a6900d1d0d6e3ac966521b70`；版本元数据提交由本节对应的本地 tag `v0.0.47` 指向。源码 ZIP `dist/v0.0.47/FPGASERV-v0.0.47-source.zip`，SHA-256 `E8C5D0996930D4757E667DBB8F0290C7F04B45874839758FFA20BA3B3C55E752`；未 push。

### CSR-off Dhrystone 实板续测

- 日期：2026-11-29
- 位流：`build/serv_gw_jtag_word_loader_nocsr_default/tangnano4k/impl/pnr/project.fs`，Programmer Operation 4 SRAM Program and Verify 通过；JTAG RAM loader 写入 606 个 32-bit 字并逐字节读回匹配。三次冷启动均使用该 CSR-off 位流和修正自检顺序的 Dhrystone 2.1 固件；未写 Flash。
- 邮箱：为避免依赖当前 loader 未提供的 USER2 CPU 邮箱，实板测试固件将 `{PASS, cycles}` 写到 RAM 地址 `0x3FFC`，并将栈顶设为 `0x3F00`；`script/tangnano4k_dhrystone_ram_result.py` 等待 30 秒后用 USER1 HOLD、SET_ADDR、READ、READ_DATA_END 读回最后一个 RAM 字。读取后保持 SERV 挂起以保留结果。
- 结果：三次冷启动及 2026-11-29 重测均读到 `0xA0290B08`，Dhrystone 标准变量自检 PASS，周期数 539,560,712。板级 PLL 输出 54 MHz，因此实板时间为 9.991865 秒、2,001.628 Dhrystones/s、1.139231 DMIPS、0.021096865 DMIPS/MHz。Verilator testbench 是 27 MHz，仿真时间 19.983730 秒；其周期数相同但时间不能直接当作板上时间。重测时重新配置 CSR-off 位流，重装并逐字读回 606 字后启动；未写 Flash。日志：`build/jtag_word_loader_cli_logs/board-program-20261129-114508.log`、`board-load-20261129-114508.log`、`dhrystone-clock-fix-retest-20261129.log`。
- 额外观察及定位：若第一次测量读回后直接 RESUME 而不重装固件，第二轮自检失败，邮箱为 `0x203D2E5A`、计时器值 540,880,474。根因是固件链接脚本漏收 `.sbss`，HOLD/RESUME 保留了未被启动代码清零的静态状态；仅在诊断构建中修正链接脚本后，连续两轮板测都 PASS。正式固件链接脚本仍待修正，详情见 [`known_failures.md`](known_failures.md)。
- 日志：`build/jtag_word_loader_cli_logs/board-program-20261129-075652.log`、`board-load-20261129-075652.log`、`dhrystone-nocsr-board-20261129.log`（包含 HOLD/RESUME 重复运行的失败样本）、`board-program-20261129-080352.log`、`board-load-20261129-080352.log`、`dhrystone-nocsr-final-20261129.log`。结果读取工具源码为 `script/tangnano4k_dhrystone_ram_result.py`。
- 当前板状态：恢复原 606-word Dhrystone 镜像，逐字读回及 PASS 结果复测通过；结果读取后 SERV 保持 HOLD，邮箱仍在 RAM。未写 Flash。

## 阶段 7：JTAG 桥 LUT 分解与 200 LUT 目标评估

- 日期：2026-11-28
- 状态：第一轮资源消融完成；串行 VERIFY CRC 实验版本仿真通过；200 LUT 完整 RAM 下载目标未达到。
- 交付物：`script/measure_tangnano4k_jtag_lut.ps1`、`doc/TangNano4K_JTAG_LUT分解实验.md`；逐变体 Gowin 工程和报告保存在 `build/tangnano4k_jtag_lut_study_20261128-finalstudy/`。
- 方法：基于 v0.0.35 stage7 Gowin 工程，分别旁路 VERIFY CRC、全部 CRC、USER2，以及固定 Wishbone 地址/数据输出。所有实验仅修改工程副本，没有改动生产 RTL。
- 资源结果：桥核心完整版本 1158 LUT；VERIFY CRC 旁路后 749 LUT（-409）；串行 VERIFY CRC 保留校验后 869 LUT（-289）；两条 CRC 旁路后 656 LUT（-502）；USER2 旁路后 1001 LUT（-157）；CRC+USER2 旁路后 469 LUT；再固定 Wishbone 写数据后 333 LUT，但该版本不可写 RAM。旧 USER1 sink 探针为 97 LUT，不含 RAM 写入。
- 验证命令：`script/measure_tangnano4k_jtag_lut.ps1 -RunId '20261128-finalstudy'`；Gowin Education V1.9.11.03，七个变体均综合、P&R 成功。串行 CRC 实验副本用 Verilator 5.055、全桥测试台验证 16 KiB RAM CRC、坏 CRC 拒绝启动、USER2 和 SERV START；副本等待上限从 100,000 延至 300,000 system clocks 后通过，仓库测试台未修改。
- 结论/遗留：主要 LUT 候选为并行 VERIFY CRC（测得消融差值 409 LUT）、USER2 状态 CDC/串行读回（157 LUT）和剩余 FIFO/协议/总线写路径。现有完整实现比 200 LUT 目标高 958 LUT；用户提出评估 PC 全量回读比对，仍需测量其接口面积和耗时。串行 CRC 当前仅在实验副本，尚未通过特性宏接入生产 RTL。
- 本地提交：待归档。

## 阶段 0：需求与计划基线

- 日期：2026-11-27
- 状态：完成
- 原始目标：16 KiB SERV RAM 程序、初步 5 秒内加载、现有格式 `.bin`、PC 命令行工具。
- 方案结论：USER1 专用块装载器；JTAGBone/Wishbone over JTAG 留作吞吐不达标时的备选；完整 RISC-V DM/DTM 暂不实现。
- 成果：需求分析稿、五阶段实施计划和本进展档案；计划将链路吞吐验证设为第一道门。
- 验证：检查文档差异和阶段验收项；未运行 RTL、综合或板级测试。
- 本地提交：`7e0155c14c52e2a036f1e5ae421c4ed92ad7e5e7`（阶段 0 文档基线；标签将在源码快照归档后指向最终 v0.0.27 归档提交）。
- 快照：`dist/v0.0.27/FPGASERV-v0.0.27-source.zip`，SHA-256 `25D88BEF2065FD06DDFD64E574FFF34432E249BADF37A8DF6A1872928235F952`；从阶段提交生成，排除了 `dist/` 与 `build/`。

## 阶段 1：USER1 吞吐原型

- 日期：2026-11-28
- 状态：完成；达到阶段吞吐和完整性门槛。该位流只做测试接收/计数/CRC，不把数据写入 SERV RAM。
- 交付物：`servant/gw_jtag_block_sink.v`、`servant/gw_jtag_block_sink_core.v`、`corescore_2x8k/tb/gw_jtag_block_sink_tb.v`；构建脚本 `script/build_tangnano4k_jtag_block_benchmark.ps1`、测速工具 `script/tangnano4k_d2xx_jtag_block_benchmark.py`、板测编排 `script/test_tangnano4k_jtag_block_benchmark.ps1`。
- 协议：USER1 IR `0x42` 收连续 LSB-first 字节；TDI 使用 MPSSE `0x1B` bit-out 命令分成 1 KiB 数据批次，每批不超过调试器接收缓冲；FPGA 计算反射 CRC-32 并计字节。USER2 IR `0x43` 通过 8 次独立字节扫描回传 `{签名 0xB1、版本 1、字节数、CRC32}`，捕获时自动推进状态字节索引。
- 验证命令：`.\corescore_2x8k\tb\run_verilator_tb.ps1 -TopModule gw_jtag_block_sink_tb -BuildTag jtag_stage1_indexed_status`（Verilator 5.055 devel）；`.\script\build_tangnano4k_jtag_block_benchmark.ps1 -OutputDir 'build\serv_gw_jtag_block_release_candidate\tangnano4k'`（Gowin EDA Education V1.9.11.03）；`.\script\test_tangnano4k_jtag_block_benchmark.ps1 -Bitstream 'build\serv_gw_jtag_block_release_candidate\tangnano4k\impl\pnr\project.fs'`。
- 结果：Verilator 通过，16384 字节测试 CRC32=`9c8359a0`。Gowin 综合、P&R、位流生成通过；资源为 528 Logic（438 LUT、90 ALU）、371 FF、5/10 BSRAM。报告有 `tck_pad_i` / 延迟 TCK 未创建时钟的 TA1132 警告，因此未作时序签核。
- 板测：Gowin Programmer CLI Operation 0 基线 IDCODE `0x0100981B`；仅 Operation 2 写配置 SRAM，未写 Flash。五轮数据/CRC测试均通过：FPGA 字节数 16384、CRC32=`9c8359a0`；测得时间约 0.192841、0.195002、0.193765、0.194310、0.194502 秒（约 84–85 KiB/s），均低于 5 秒。第五轮耗时 0.194502 秒，速率 84235.5 B/s；日志也确认 IDCODE `0x0100981B` 前后可读。
- 日志：完整编排 `build/jtag_block_benchmark_logs/board-20261128-003230.log`；复测 `block-20261128-003302.log`、`block-20261128-003303.log`；发布候选 `board-20261128-003518.log`；第五轮 `board-20261128-004004.log`；Verilator 输出对应 build tag，Gowin P&R 日志 `build/serv_gw_jtag_block_release_candidate/tangnano4k/build-resume.log`。
- 位流：`build/serv_gw_jtag_block_release_candidate/tangnano4k/impl/pnr/project.fs`，SHA-256 `9D0D5F381B74B6982D555F6A24C4ADC9736B4250116A9C352F1C2F1980883376`；仅为阶段 1 测试位流，非 SERV RAM 加载位流。
- 结论/遗留风险：USER1/JTAG 路径有充分吞吐余量；实验不证明地址写 RAM、CPU 保持复位、程序启动或最终 CLI 已实现。BL702 的公开 Sipeed 固件源码标出 4 KiB JTAG RX 缓冲和 64 字节 USB 包；本板实测也显示单条 16 KiB 命令会造成 MPSSE 失步，因此复用 1 KiB 命令批次。源码参考：[Sipeed `jtag_process.c`](https://github.com/sipeed/RV-Debugger-BL702/blob/main/firmware/app/usb2uartjtag/jtag_process.c#L82-L84)。
- 本地提交/归档：阶段功能提交 `903203bfebdc3fd0bb11cb425cba2102ce410700`；归档提交 `080450fe9d88acb3951bfa03fa14a298f024a9ec`；源码快照 SHA-256 `27D96E47CA5C73D113C2F7E3FF0EC110A2CBC897A94FC6F6604FE18701AD08CB`；标签 `v0.0.28` 指向记录上述信息的最终元数据提交 `fe146828ac647e1f11c0312243eeeb89bcc8e606`。

## 阶段 2：16 KiB RAM 与 CPU 控制

- 日期：2026-11-28
- 状态：完成阶段仿真和目标器件 P&R；未下载本阶段位流至实板。USER1 到 RAM 的真实数据通道仍待阶段 3。
- 交付物：`servant/servant_jtag_ram_system.v` 在单核 SERV 与 RAM 之间提供 16 KiB 外接程序 RAM；`servant/servant_tangnano4k_jtag_ram.v` 保留 54 MHz 板级时钟并接入 USER1 选择；`servant/gw_jtag_loader_mode.v` 将 USER1 选择作为模式请求。控制请求经过两级 system-clock 同步后，loader 模式复位 SERV 并独占 RAM；退出该模式后 SERV 取指运行。构建脚本为 `script/build_tangnano4k_jtag_ram_stage2.ps1`，仿真为 `corescore_2x8k/tb/servant_jtag_ram_system_tb.v`。
- 地址与错误：RAM byte address 范围为 `0x0000–0x3FFF`。loader 总线使用 32 位、四 byte-lane Wishbone 访问，要求 word 对齐；越界及未对齐请求返回 ACK+ERR，且屏蔽 RAM 写周期，避免低位截断导致写回绕。16 KiB RAM 由 4096 个 32 位字组成；系统复位不清除 RAM 数据。
- 仿真命令：`.\corescore_2x8k\tb\run_verilator_tb.ps1 -TopModule servant_jtag_ram_system_tb -BuildTag jtag_stage2_final`；Verilator 5.055 devel。用例逐字写入并读回全部 4096 个字，逐 lane 更新末字，检查越界/未对齐错误和 system reset 后内容保持，再装入 RV32I 小程序并释放 SERV，通过 GPIO 写出观察到程序执行。
- 仿真结果：`PASS servant_jtag_ram_system_tb: 16 KiB readback, lanes, reset hold/release, SERV execution`。警告包括仓库既有的 `rtl/serv_synth_wrapper.v` 缺少 `o_ren` 端口、`servant_ram.mem` 的 Verilator public 信号告警，以及 Verilator/MinGW 头文件宏告警；没有新模块结构告警。
- Gowin 命令：`.\script\build_tangnano4k_jtag_ram_stage2.ps1 -OutputDir 'build\serv_gw_jtag_ram_stage2_final\tangnano4k'`；Gowin EDA Education V1.9.11.03，器件 `GW1NSR-LV4CQN48PC6/I5`；综合、P&R 和 bitstream 生成通过。
- Gowin 结果：484 Logic（413 LUT、71 ALU）、293 FF、9/10 BSRAM（8 SP 用于 16 KiB 主 RAM，1 SDPB 用于 SERV RF）。资源余量仅 1 个 BSRAM。P&R 报 `tck_pad_i` 被识别为时钟但没有建立时钟约束（TA1132）；本阶段没有完成 TCK 域数据 CDC，也不宣称时序签核。最终测试位流 SHA-256：`F9789DEE46D6E3FA57B9CA636F1B4148A22BA1034C690CC4866CB8009C26E7AA`。
- 限制：板级顶层当前把 USER1 选择同步为 loader mode，但 JTAG loader Wishbone 输入固定为零。因此只验证了逻辑模式控制、RAM/CPU 仿真和综合可实现性，尚未实板写 RAM；阶段 3 要接入 TCK 接收/CDC 并在写入成功及校验后显式启动 CPU。误差响应和 CPU reset 控制是阶段 2 RTL 的直接接口行为，尚未由 PC 工具操作。
- 本地提交/归档：阶段功能提交 `7299c79aa6f834f928efa965fcbfc72b3bb9a596`；源码快照归档提交 `ddb9c3563c0509b6a596507b6459462093396b07`；ZIP 为 `dist/v0.0.29/FPGASERV-v0.0.29-source.zip`，SHA-256 `96DB0076AC45395880CBD9C6D95A946AD94E8D6C5085065CF89EE8C31A550EDA`。最终版本标签 `v0.0.29` 指向归档元数据提交。

## 阶段 3：USER1 RAM 块桥 RTL

- 日期：2026-11-28
- 状态：RTL 协议仿真和 Gowin P&R 通过；实板数据包解析未通过，不能宣称已实现可用的板级 RAM 装载。
- 交付物：`servant/jtag_user1_ram_bridge_core.v`（USER1 接收、TCK/system-clock FIFO CDC、Wishbone RAM 写入/回读 CRC、USER2 状态、CPU HOLD/START）；`servant/gw_jtag_user1_ram_bridge.v`；更新的 `servant/servant_tangnano4k_jtag_ram.v`；`corescore_2x8k/tb/jtag_user1_ram_bridge_tb.v`；`script/build_tangnano4k_jtag_ram_stage3.ps1`；板测探针 `script/tangnano4k_d2xx_jtag_ram_bridge_test.py`。
- USER1 帧格式：12 字节头 `JR, version=1, opcode, address[31:0] LE, length[15:0] LE, sequence[15:0] LE`，随后 payload 与 CRC32 LE（CRC 覆盖头与 payload）。WRITE opcode 1，每块最多 512 字节；VERIFY opcode 2，header 地址/长度指定回读区间，payload 为期望 CRC32；START opcode 3 仅 VERIFY 成功后释放 SERV；HOLD opcode 4 重新保持。USER2 IR `0x43` 返回 `{0xB2, version=1, status, sequence, bytes, 0}` 状态。
- 仿真命令：`.\corescore_2x8k\tb\run_verilator_tb.ps1 -TopModule jtag_user1_ram_bridge_tb -BuildTag jtag_stage3_final`（Verilator 5.055 devel）。`PASS jtag_user1_ram_bridge_tb`：32 块覆盖 16 KiB、RAM 回读 CRC、末尾 byte lane、坏 CRC 不释放 CPU、未 VERIFY 的 START 拒绝、USER2 状态回读，然后执行 16 字节程序并观察 GPIO。输入为确定性测试图样，不是随机映像。
- Gowin 命令：`.\script\build_tangnano4k_jtag_ram_stage3.ps1 -OutputDir build\serv_gw_jtag_ram_stage3_final\tangnano4k`；Gowin Education V1.9.11.03，`GW1NSR-LV4CQN48PC6/I5`。综合、布局布线、位流生成通过。资源为 1,523 LUT + 202 ALU、1,003 FF、10/10 BSRAM；桥接 FIFO 用掉最后一个 BSRAM。报告有 TCK/延迟 TCK 未创建时钟的 TA1132 警告，没有 TCK 时序签核。正式阶段位流 SHA-256：`AC6055F7FB337AE6B61ED27E7F3E13D9B5E6C85B26D8B4674B7776B912633B6E`。
- 实板试验：Programmer Operation 4 完成 SRAM Program and Verify（`build/programmer_logs/tangnano4k-sram-20261128-020001.log`），之后 Operation 0 仍读到 IDCODE `0x0100981B`。D2XX USER2 初始 `0xB2` 签名可读；发送首个 528 字节块后状态为 BAD_FRAME。诊断构建确认 USER1 FIFO 收到 528 个帧字节、结束边界到达，诊断头字节为 `4A 52 01`，但解析未完成。本轮没有 RAM CRC 成功、SERV 启动或 5 秒通过证据。正式阶段位流已重新写入配置 SRAM，未写 Flash。
- 失败日志：`build/jtag_ram_bridge_logs/bridge-20261128-014749.log`、`bridge-20261128-015026.log`、`bridge-20261128-015157.log`、`bridge-20261128-015711.log`。阶段 5 须先修复实板解析差异，再测完整 16 KiB、RAM CRC、启动及耗时。
- 本地提交/归档：阶段功能提交 `a65825a1a7d58ce576b6b98f4f1aa01c49c9a276`；源码快照归档提交 `91ca13efee19b6aa925e8c5f5c60fe9530c7c786`；ZIP `dist/v0.0.30/FPGASERV-v0.0.30-source.zip`，SHA-256 `D6A4C8217DA3B55216E3EDAE7700582931A04C326ACE6FC6411B24273BE98B78`。最终 tag `v0.0.30` 指向记录上述信息的元数据提交。

## 阶段 4：PC CLI

- 日期：2026-11-28
- 状态：主机侧 CLI 和无硬件协议/输入检查完成；未在板上完成 RAM 写入，5 秒目标未实测。
- 交付物：`script/tangnano4k_serv_load.py` 为用户命令行；`script/tangnano4k_jtag_ram_protocol.py` 提供 USER1 帧、D2XX 移位、USER2 状态解码和等待 ACK；阶段 3 硬件探针改为复用协议模块。
- 输入规则：接受 1–16,384 字节 raw `.bin`，从 RAM 地址 0 开始，尾部补零到 16 KiB，避免旧程序残留；输出输入文件 CRC 与完整 RAM 镜像 CRC。超容量、空文件、DLL 缺失会报错。
- 操作：前提是 Gowin 配置 SRAM 已运行 RAM bridge 位流；CLI 不写 FPGA 配置 SRAM/Flash。USER1 分 512 字节发 HOLD、32 个 WRITE、全 16 KiB VERIFY、可选 START；每帧检查 USER2 状态，超时按 `--retries` 重传同一序号。`--no-start` 只校验并保持 SERV 复位。自动记录日志。
- 示例：`python script/tangnano4k_serv_load.py firmware.bin --channel 0`；保留复位：`python script/tangnano4k_serv_load.py firmware.bin --no-start`。详见 `python script/tangnano4k_serv_load.py --help`。
- 验证：Python 3.12 `py_compile` 通过；CLI `--help` 正常；USER1 帧头/长度/CRC 编码、16 KiB 输入与填充路径通过无硬件检查。没有运行板级加载，因为阶段 3 同一位流的 USER1 帧在实板仍报 BAD_FRAME。
- 结论/遗留：5 秒门槛包含整段 RAM 写、VERIFY 和 START；仍须阶段 5 实板测量。协议超时、重试及运行行为未实板验证。
- 本地提交/归档：阶段功能提交 `424383ed22e30c6bbefedbabc901b8f8526059b5`；源码快照提交 `90db73bfae07e2eac042a303b0ec78c8336c878b`；版本元数据提交 `b9077e4`，tag `v0.0.31` 指向该提交。源码 ZIP 为 `dist/v0.0.31/FPGASERV-v0.0.31-source.zip`，SHA-256 `301990F8E86159782E3C28F54A44D75E66CAE106DC2A33C09C0E0C27AA102BD9`。本阶段只证明主机侧 CLI/协议逻辑，不证明 USER1 桥接可在实板工作。

## 阶段 5：实板解析与端到端验证（完成）

- 日期：2026-11-28
- 状态：完成。定位并修正实板 USER2 状态字节索引在 IR 重选后未归零，以及 Capture/Shift 结束标记可能抢在最后一个 TDI 位之前入 FIFO 的问题。
- RTL/协议改动：`servant/jtag_user1_ram_bridge_core.v` 在 USER2 新选择时将状态字节索引归零；USER1 Capture/Shift 回落时先置 `marker_pending`，下一延迟 TCK 周期再把帧尾标记写入 FIFO，给末尾 TDI 位一个采样周期。USER2 最后一个状态字节目前回报解析状态/错误标志/CRC 索引的诊断字段；主机一次 MPSSE 事务读取完整 64 位状态，避免逐字节 USB 往返。状态字段布局为 `{state[2:0], frame_error, header_error, crc_index[1:0]}`。
- 仿真/综合：Verilator 5.055 devel 的 `jtag_user1_ram_bridge_tb` 通过（16 KiB 分块写、FIFO CDC、RAM CRC、CRC 错误保持复位、USER2 状态及 START）。Gowin Education V1.9.11.03 综合、P&R、位流生成通过；资源为 1714 Logic、1033 FF、10/10 BSRAM。TA1132 提示 `tck_pad_i` / 延迟 TCK 被推断为时钟但未建立约束，未做 TCK 时序签核。
- 实板 16 KiB 三轮：`script/test_tangnano4k_serv_load.ps1 -Image build/jtag_ram_bridge_probe_16k.bin -Rounds 3`；每轮输入 CRC32 与 RAM CRC32 均为 `9c8359a0`，32/32 个块写入、完整 RAM VERIFY 及 START 通过。耗时 1.353789、1.340558、1.348006 秒，平均 1.347 秒，均低于 5 秒端到端目标。
- 实板小映像：4 字节 `.bin` 运行 `-NoStart -Rounds 1` 成功，尾部填零后的 16 KiB RAM CRC32=`b9c81efa`，并确认 SERV 保持复位。
- 位流：`build/serv_gw_jtag_ram_stage5_frametail/tangnano4k/impl/pnr/project.fs`，SHA-256 `2068FD90BD2E714B788257990F6296D4AA4AE667F1CE96A985E0C50D40F13D31`。Programmer Operation 4 SRAM Program and Verify 成功，日志 `build/programmer_logs/tangnano4k-sram-20261128-024944.log`。所有板测都只写 FPGA 配置 SRAM，未写 Flash。
- 限制与遗留：板上确认的是 RAM 内容 CRC、协议 VERIFY 和 SERV START ACK；未从外部观测任意加载程序的功能输出。每轮耗时包括 HOLD、32 个 WRITE、完整 VERIFY 和 START。实板验证脚本及每轮日志位于 `script/test_tangnano4k_serv_load.ps1`、`build/jtag_loader_logs/`。
- 本地提交/归档：阶段功能提交 `47df3576e0843c2372b7f1226be093efe5dda967`；源码快照提交 `4a9b7c91b89cc27c8e230ceceed5812d050d8ea5`；版本元数据提交 `7db1ee63147b75b13bfe6b2639d6082f8b6a4b42`，tag `v0.0.32` 指向该提交；ZIP `dist/v0.0.32/FPGASERV-v0.0.32-source.zip`，SHA-256 `F0E0BD2987B9BC5E9C1E72107F1B38644C0C696B25620F5E198BE315BCC921F0`。

## 阶段 6：Dhrystone 自动计时与 USER2 回读

- 日期：2026-11-28
- 状态：实板 Dhrystone 运行、自检和自动计时回读通过；单次全长 RAM VERIFY 对新计时映像失败，已用分段 CRC 验证规避，根因未确认。
- RTL：将 SERV 软件邮箱 `0xC0000000` 的 32 位内容接到 USER2 状态读回。邮箱非零且 SERV 已运行时，状态字段承载 `cycles[30:0]` 和 `pass`；主机只选择 USER2，不进入 USER1，不会令 CPU 保持复位。`corescore_2x8k/tb/jtag_user1_ram_bridge_tb.v` 增加了 USER2 邮箱字段仿真检查。
- PC 脚本：`script/tangnano4k_dhrystone_result.py` 轮询 USER2 并记录结果日志；`script/tangnano4k_serv_load.py` 新增可选 TCK 频率，默认 1 MHz，并将 RAM VERIFY 默认拆为 8 个 2 KiB CRC 范围；`script/tangnano4k_ram_crc_probe.py` 按可配置范围检查写入的 RAM 内容。
- 固件：基于本机已有的 Dhrystone 2.1 源和固定运行时构建 20,000 次 SERV 固件。生成物保存在忽略目录 `build/dhrystone_jtag_result/`，大小 2359 字节；工具为 xPack `riscv-none-elf-gcc 15.2.0-1`。构建命令含 `-std=gnu89 -D TIME -O3 -ffreestanding -fno-builtin -fno-common -fno-strict-aliasing -march=rv32i_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax`。固件源码/构建脚本尚未纳入版本控制。
- 计时结果：邮箱 `0xB2010520290B0801`；`DHRYSTONE_SELF_TEST=PASS`；539,560,712 周期，板级 PLL 输出 54 MHz，实板为 9.991865 秒；2,001.63 Dhrystones/s、1.1392 DMIPS、0.021097 DMIPS/MHz。重复测量得到完全相同周期数。最终 PC 日志：`build/dhrystone_logs/result-20261128-094354.log`。
- 加载结果：32/32 WRITE 完成，8/8 VERIFY 范围通过并 START；最终重复加载端到端 1.635349 秒，RAM CRC32=`4775af4a`。主机日志：`build/jtag_loader_logs/load-20261128-094352.log`。在 Dhrystone 邮箱非零时重新装入 blinky 也通过 8/8 VERIFY、START（1.625455 秒），证明 HOLD/复位清除邮箱状态后 USER1 再下载可用；随后恢复 Dhrystone 作为板上当前程序。所有操作仅写配置 SRAM，未写 Flash。
- 实板位流：stage7 `build/serv_gw_jtag_ram_stage7_dhrystone_result/tangnano4k/impl/pnr/project.fs`，SHA-256 `B8A2852EE2F94A91B573A1D9A9B7267175D226B81750E077167567D5F9797BB5`；Gowin Education 1.9.11.03 综合、P&R、bitstream 生成及 Programmer SRAM Program and Verify 通过。TA1132 的 TCK 未约束警告仍在，不能视为时序签核。
- 回归：`corescore_2x8k/tb/run_verilator_tb.ps1 -TopModule jtag_user1_ram_bridge_tb -BuildTag dhrystone_stage6_regression` 通过（Verilator 5.055 devel）；`script/tangnano4k_serv_load.py`、`script/tangnano4k_dhrystone_result.py`、`script/tangnano4k_ram_crc_probe.py` 的 `py_compile` 和 `--help` 均通过（Python 3.12.10）。只有既有 PINMISSING/宽度/UNOPTPUBLIC 和 MinGW 头文件警告。
- 结论与遗留：此前人工计时的 13.83 秒与本次自动计时 19.98 秒差异明显；两次固件构建环境未完全统一，当前以 USER2 读取的硬件周期为本次正式样本，后续应固定工具链后复测。全长 VERIFY CRC 错误根因未解决，已知规避方式是分段验证。
- 本地提交/归档：阶段功能提交 `fc37165`；源码快照与发行说明提交 `6eb4cae`；最终版本元数据提交 `75f85e3`，本地 tag `v0.0.33` 指向该提交。源码 ZIP `dist/v0.0.33/FPGASERV-v0.0.33-source.zip`，SHA-256 `23F3FE9CAC7858591A8D1151649936283F4C6CEC47223FB9F0D68DAC0471211B`。

## 阶段 8：SERV 4-bit Dhrystone 与 ACK 门控复核

- 日期：2026-11-29
- 状态：W=4 实板三轮通过；本阶段把 CSR-off loader 默认宽度设为 4，并为构建/系统仿真脚本增加 `-ServWidth` 参数。
- ACK 复核：SERV load 数据寄存器 `serv_bufreg2.i_load` 接 `dbus_ack`；`serv_state.o_rf_wreq` 包含 `i_dbus_ack`，所以数据锁存和寄存器文件写回受总线 ACK 驱动。发现的遗漏在系统封装：RAM 的寄存器 ACK 没有同时与 `cpu_cyc` 限定。修复为 `!i_loader_mode && cpu_cyc && ram_ack`。W=4 集成仿真增加无请求时 ACK 必须为低的断言。
- 验证：`script/test_tangnano4k_jtag_word_loader_system.ps1 -OutputDir build/jtag_word_loader_stage4_system_w4 -ServWidth 4`，Verilator 5.055 通过 SERV 启动/HOLD、随机 RAM 读写、边界错误、USER2、abort、RESUME 及 stale ACK 断言。Gowin Education V1.9.11.03 的 W=4 CSR-off 综合、P&R 与 bitstream 通过，资源 621 LUT + 67 ALU；TA1132 TCK 未约束警告仍在。
- 实板 Dhrystone：xPack `riscv-none-elf-gcc 15.2.0-1`，RV32I、`-O3`、Dhrystone 2.1、20,000 次、54 MHz；固件 2,423 字节（606 words），`.sbss*`/`.scommon` 已纳入诊断链接脚本清零范围。USER1 逐字节回读 PASS，三轮读到 `0x8A12BD28`、PASS、169,000,232 周期。时间 3.129633926 s，6,390.524 Dhrystones/s、0.0673552 DMIPS/MHz；相对相同工具链与频率的 W=1 样本约 3.193 倍。程序加载与三轮日志在忽略目录 `build/jtag_word_loader_cli_logs/`。
- 位流：忽略目录 `build/serv_gw_jtag_word_loader_nocsr_w4_ackfix/tangnano4k/impl/pnr/project.fs`，SHA-256 `0BEDA2604C0E76EE52D4B0A9238742693D04C8E64A67D049F50D45A6C8499B6F`。实板只写 FPGA SRAM；当前读取后 SERV 保持 HOLD，未写 Flash。虽然修正版位流三轮都通过，但布线也因重建变化，不将此前所有 USER1 不稳定唯一归因为 ACK 门控。
- 文档：`Dhrystone性能对比.md`、`known_failures.md` 和 `project_status.md` 已同步结果与 ACK 结论。

## 阶段 9：1-bit SERV 压缩指令 Dhrystone（2026-11-29）

- 截至 2026-11-29：综合与系统仿真通过，但旧 USER1 loader 的板测回读异常，因此当时未完成 Dhrystone 跑分；问题已由本档案末尾 2026-12-01 的末位标记 loader 补测解决。
- 配置：Tang Nano 4K，SERV W=1、`COMPRESS=1`、`ALIGN=1`、CSR-off、54 MHz。xPack GCC 15.2.0-1，Dhrystone 2.1、20,000 次、`-O3 -march=rv32ic_zicsr -mabi=ilp32`；binary 1,759 字节，反汇编确认含压缩指令。
- 验证：Verilator 系统仿真通过。Gowin Education V1.9.11.03 综合/P&R通过，781 LUT、43 ALU、459 FF、9/10 BSRAM；Programmer Operation 4 SRAM Program and Verify 成功，位流 SecurityBit OFF。未写 Flash。
- 板级异常：CLI 首字回读 `0x03000000`，预期 `0x00004137`；在 `0x3FF0` 写已知字 `0xA55AC33C` 后仍读回 `0x03000000`。USER2 保持 HOLD，未报状态错误。未恢复 SERV，因此没有分数。
- 中间结果全部保存在忽略目录 `build/`；具体路径、哈希和现象见 [`known_failures.md`](known_failures.md) 与 [`project_status.md`](project_status.md)。后续先查 USER1 TDO 数据捕获链路，再进行板测。
- 27 MHz 对照：PLL 用 `IDIV_SEL=1`、`FBDIV_SEL=1`、`ODIV_SEL=32`（VCO 864 MHz），P&R 确认系统时钟 27.000 MHz、Actual Fmax 48.454 MHz。SRAM Program and Verify 成功；USER1 首字回读仍为 `0x01004137`（预期 `0x00004137`），降低 MPSSE TCK 到 1 MHz 后读回数据仍有变化。CPU 保持 HOLD，未执行固件，Dhrystone 无有效成绩；未写 Flash。
- READ 状态与 continuation 检查（2026-11-29）：`script/check_tangnano4k_read_mode.py` 在发送 `READ` 后切 USER2 读到 `0x50`（HOLD、READ_MODE 均置位），确认 Update-DR 已被接受。随后 USER1 continuation TDO 返回 `0x01004037`，END 扫描返回 `0x02077111`；镜像前两字期望 `0x00004137`、`0x02977111`，均不匹配。END 后状态为 `0x10`。因此读模式进入问题已排除，但当前读值仍无法区分 RAM 写入错误与 TDO 位采样/解码错误。日志：`build/jtag_word_loader_cli_logs/read-mode-check-20261129-234924.log`。未重配位流、未写 Flash，SERV 保持 HOLD。
- TCK 延迟级数板测（2026-11-30）：将 `gw_jtag_user1_word_loader` 的延迟级数参数化，通过 `script/build_tangnano4k_jtag_word_loader.ps1 -JtagTckDelayStages N` 构建 RVC W=1 位流。4、6、10、12 级都能 SRAM Program/Verify，但 USER1 发 HOLD 后 USER2 仍为 `0x00`；原 8 级可确认 HOLD=`0x10`、READ_MODE=`0x50`。恢复 8 级后 continuation 仍读到旧控制字 `0x03000000`，下一字 `0x00000000`，与初始化 RAM 的 `0x40000537`、`0x00050513` 不符。级数会影响 JTAG 命令采样，8 级仅恢复控制命令确认，未解决 TDO 数据回读。资源随延迟级数 4/6/8/10/12 为 777/779/781/783/785 LUT，其余分别为 43 ALU、459 FF、9/10 BSRAM。日志与位流保存在忽略的 `build/` 下；最终恢复原 8 级位流，SERV 保持 HOLD，未写 Flash。

## 后续阶段记录模板

### 阶段 N：名称

- 日期：
- 状态：
- 交付物：
- 验证命令与工具版本：
- 结果及日志位置：
- 结论/遗留风险：
- 本地提交：


## 2026-11-30：单系统时钟域同步采样探测

- 目标：按“系统时钟远快于 TCK”的前提，让扫描接收、控制和 Wishbone 路径都由 54 MHz `sys_clk` 驱动；TCK 经同步后只作为移位使能。
- RTL：新增 `servant/jtag_user1_word_loader_sync_ip.v`，将 Capture/Update qualifier 同步沿独立检测，避免只在同步 TCK 上升同拍处理 TAP 状态信号。
- 仿真：Verilator 5.055、55.56 MHz system clock、异步 2.5 MHz TCK，HOLD、WRITE、连续读及 READ_DATA_END 检查通过。测试台未实例化 Gowin GW_JTAG 硬核模型。
- 构建：Gowin Education V1.9.11.03 综合/P&R 通过，765 LUT、43 ALU、447 FF、9/10 BSRAM。位流在 `build/serv_gw_jtag_word_loader_rvc_w1_tcksync_eventfix_explicit_end_20261130/tangnano4k/impl/pnr/project.fs`，SHA-256 `1D18A3237D85834AD4962993EC9B8CD583F096CA469F060875C07EF3E5F5C676`。保留 TA1132 TCK 未约束提示。
- 板测：SRAM Program and Verify 成功，未写 Flash。一次探测确认 HOLD=`0x10`、READ=`0x50`，并从 RAM 正确读回 `0x40000537`、`0x00050513`；但 WRITE 状态未确认，READ_DATA_END 未清 READ。重新配置后另一次 HOLD 仍为 `0x00`，因此结果不稳定。
- 当前状态：单系统时钟域是正确的目标架构假设，但此同步采样实现还没有可靠板级验证；最后一次 HOLD 未确认，不能断言 SERV 目前处于挂起。保留原 8 级延迟路径以便回退。
- 日志：`build/jtag_user1_word_loader_sync_eventfix_asserts_20261130/test.log`、`build/programmer_logs/tangnano4k-sram-20261130-002707.log`、`build/jtag_word_loader_cli_logs/read-mode-check-tcksync-eventfix-20261130.log`、`build/jtag_word_loader_cli_logs/read-mode-check-tcksync-end-split-fresh-20261130.log`。
- 下一步：在 USER2 预留位加入 USER1 Update 事件诊断，区分 TAP 更新未采到、token 内容错误和模式状态处理错误；确认事件边界后再稳定性复测。
### 同步采样失败定位补充（2026-11-30）

- 更新事件：诊断 trace 中 HOLD 命令使 USER1 Update toggle 翻转，说明 Update-DR 已到达系统域；mailbox 读回却是 control=0、opcode=0x08，而主机发送 control=1、opcode=0x04，符合 33 位 token 位移错一位的特征。
- 仿真信号：原 Capture/Shift qualifier 与同步 TCK 分开采样的方案，扫描边沿计数偶发 33/34；SET_ADDR 帧的 TDI 重组有时等于前一条 READ。后续固定 33 个 TCK、或多等一个 sys_clk 采 TDI 都没有通过回归，因此均未保留为有效修复。
- 读回现象：RAM 读取在错误扫描阶段提前推进，continuation 读到下一 word 或 word 右移一位。根因范围指向 TCK/TDI 与 Capture/Shift qualifier 在同步器中的相位对应关系；具体 Gowin GW_JTAG 输出时序还未由硬核模型或官方时序资料证实。
- 当前动作：没有再次下载、没有写 SRAM 或 Flash；未确认板上 SERV HOLD。保留原 8 级 TCK 延迟链作为可回退版本。测试输出保存在 `build/jtag_user1_word_loader_sync_trace_edgefix_20261130/test.log`、`build/jtag_user1_word_loader_sync_trace_shiftcount_20261130/test.log`、`build/jtag_user1_word_loader_sync_phasefix_20261130/test.log`。
- 下一步：先获取并对照 GW_JTAG 的 TDI 更新、DRCK、Capture/Shift 关系；在模型中扫描 sys_clk/TCK 相位，要求每帧 mailbox 等于发送的 33-bit token 且 TDO 按 JTAG 位序还原，再决定是否重新板测。

- 资料复核（2026-11-30）：Gowin UG290 描述标准 TAP 状态和 Shift-DR 的传输次序，但没有公开本文所需的 GW_JTAG 原语级 TDI/DRCK/合并状态输出先后细节。LiteX 开源实现注释指出 TDI 是 TCK 注册输出、Capture/Shift 合并；它用专用 `jtag` 时钟域重建状态、TCK 经 8 级 LUT 延迟，并用异步 FIFO 跨到系统域。结合本项目同步仿真中的 33/34 次漂移，系统时钟更快并不足以保证多个独立同步信号的相对相位。下一步先校准“JTAG 前端 TCK 域 + 单 token 跨域”，而不是继续把失败的 sys_clk 全同步版本当作可用实现。文档链接和适用限制见 [`known_failures.md`](known_failures.md)。

### TDI 一拍流水假设复测（2026-11-30）

- 采纳用户指出的 primitive 时序假设作为待验证主线：TCK 首沿采入 pad TDI，用户逻辑随后才看见 `tdi_o` 对应位，消费应落在后续沿。
- 在同步扫描器中加一位 pending TDI 并在 Update 时补末位，仍出现 SET_ADDR `0x101000000` 被 mailbox 读成 `0x103000000`，导致地址提前加 4；连续读回第二测试字而非第一字。继续延后一拍系统时钟则令 WRITE `0x102000000` 变成 `0x004000000`。日志分别为 `build/jtag_user1_word_loader_sync_tdipending_trace_20261130/test.log` 和 `build/jtag_user1_word_loader_sync_tdipending_settle_20261130/test.log`。
- 当前 RTL 已撤回未通过的试验；未重新下载任何位流。该失败说明两种简单延迟处理均不正确，不能否定用户的 primitive 时序判断。后续先用最小模型逐沿对齐 pad TDI、GW_JTAG `tdi_o`、TCK 检测、移位寄存器与 Update；确认完整 33 位再改 RTL。

### Capture/Shift qualifier 相位模型试验（2026-11-30）

- 按可能的 qualifier 时序建立矩阵：边沿后生效、边沿前生效、最后移位边沿后立即撤销、以及延至 Shift 退出后撤销；每帧新增 33 位移位和完整 mailbox 相等断言。
- 两级 qualifier 同步链仅在边沿后延迟至少 13 ns 的模型下稳定；三级 qualifier 同步链在 0–35 ns 共 36 个边沿后延迟模型下全部通过，RAM 两字回读正确。提前生效与延至退出后撤销均导致 34 位并被断言捕获。
- 新增可复现脚本 `script/test_jtag_user1_word_loader_sync_matrix.ps1`；运行结果 `PASS: 36`、`34-bit rejection: 2`。明细日志和 CSV 位于忽略目录 `build/jtag_user1_word_loader_sync_matrix_final_20261130/`。
- 解释范围仅限测试台假定：它没有 Gowin GW_JTAG primitive 模型；尚未综合或下载位流，也没有板测。三级同步列为候选，不宣称硬件根因已确认。
- Gowin Education V1.9.11.03 构建（`JtagTckSync=1`、CSR=0、SERV W=4、COMPRESS=0）综合、P&R、FS 生成通过；资源 676 Logic（620 LUT、56 ALU）、461 FF、9/10 BSRAM。位流 SHA-256 `8CB3D09D31D281D049443E298B801F491596491B0139EC80994385D2A5A2AE0F`，仅保存在忽略目录；没有下载或写板。TA1132 `tck_pad_i` 未建时钟约束，未作时序签核。

### 两级同步与 USER2 计数上板试验（2026-11-30）

- 用户要求所有异步输入同步链统一两级，并直接用单板实测移位计数。已将 `capture_sync` 从三级改为两级，TCK、TDI、Update、USER1/USER2 同为两级；新增 `JTAG_SCAN_COUNT_TRACE`，USER2 以 8 位回报系统域计数。计数器统计 qualifier 有效时检测到的 TCK 上升沿，并跳过首个边界沿。
- 构建：Gowin Education V1.9.11.03、GW1NSR-LV4CQN48PC6/I5、CSR=0、SERV W=4、COMPRESS=0、TCK 直连、计数 trace 开启。综合/P&R/位流生成通过，679 Logic（612 LUT、67 ALU）、460 FF、9/10 BSRAM；有 TA1132 未约束时钟警告。位流 SHA-256 `B62783A94F5569D56729D1A4C0117BD09F3F9E927E7F2BC25C2ECD819F845284`。
- 板测：SRAM Program and Verify 成功，User Code=`0x000061D2`；未写 Flash 或 SERV RAM。10 次连续全零无操作 USER1 扫描并经 USER2 读取，结果为 32（8 次）、33（1 次）、64（1 次）。较早 6 位计数版本还读到 63，故改为完整 8 位后复测。
- 结论：板上计数回读链路可用，但同步计数不稳定，当前不能确认每个 USER1 scan 正好被计为 33 位。读数是 RTL 在系统时钟域对 TCK/qualifier 的计数，不是外部逻辑分析仪直接测得的 pad 边沿总数；64 说明 qualifier/边界检测还有异常，需要进一步定位。此次没有复测 HOLD、RAM 写读或 SERV 运行。
- 自动化：`script/build_tangnano4k_jtag_word_loader.ps1` 增加 `-JtagScanCountTrace` 参数；新增 `script/read_tangnano4k_jtag_shift_count.py` 与 `script/test_tangnano4k_jtag_shift_count.ps1`，后者只写配置 SRAM 并自动连续读 10 次。板测日志：`build/jtag_shift_count_logs/sram-program-20261130-085630.log`、`read-count-20261130-085630.log`。
- 非时序仿真检查：Python CLI 5 项既有单元测试通过；PowerShell 测试脚本可解析。没有运行异步时序仿真。改动未提交：两级/33 位板级验收未通过，且相关源码和文档已有任务前未提交修改。

### Update、TDI 与 Capture/Shift 边沿修正（2026-11-30）

- Update token 现在只在同步后的 TCK 下降沿、且 USER1 与 Update-DR 都有效时提交；不再把同步后的 Update 状态上升当作提交时刻。
- 检查其他扫描信号后，TDI 使用两级同步后的当前值；检测到 TCK 上升后延后一拍系统时钟消费。Capture/Shift qualifier 在 TCK 低相位保存，并随同步 TCK 边沿处理；在检测到 qualifier 低的 TCK 边沿重新武装，避免结束 Shift 时 qualifier 先撤销造成末位漏采。
- Verilator 定向和默认行为模型各通过 7 帧，33 位计数、token 与 mailbox 一致，RAM word0/1 回读正确；增加了 `token_valid` 必须来自前一周期 Update 提交的断言。日志位于 `build/jtag_user1_word_loader_sync_update_edge_phase17_v4/` 与 `build/jtag_user1_word_loader_sync_update_edge_default_v4/`。
- 这些仿真没有 Gowin GW_JTAG 原语模型，因此只确认 RTL 对这些输入序列的处理；尚未综合或上板。需在获准的 SRAM-only 板测中验证真实原语时序后，才能判断同步版是否稳定。

### 同步边沿候选 SRAM 板测（2026-11-30）

- 新增可复用脚本 `script/test_tangnano4k_jtag_sync_edgefix.ps1`：先执行 Programmer Operation 4（SRAM Program and Verify），再调用 `check_tangnano4k_read_mode.py`。诊断不写 Flash 或 SERV RAM，并在 HOLD 未确认时停止。
- Gowin 构建位流 `build/serv_gw_jtag_word_loader_tcksync_edgefix_20261130/tangnano4k/impl/pnr/project.fs`；682 Logic（615 LUT、67 ALU）、461 FF、9/10 BSRAM；TA1132 提示 TCK 未约束。SHA-256 `34069F2A14CDFC7143C36EF69C8095C3478908BA2151F3B34158D36DD8A7F891`。
- SRAM Program and Verify 成功，User Code=`0x000013D8`；随后只读 Programmer 读码仍为 IDCODE=`0x0100981B`。HOLD 检查未通过，USER2 读值 `0x20`，trace 字段显示 opcode `0x08`、control `0`；8-bit USER2 重复三次也是 `0x20`。诊断在 RAM 数据写入前终止，Flash 与片内 RAM 未写。
- 当前不能断言是 TDI token 采样错误：33-bit USER2 trace 的状态和 mailbox 同时呈现一位左移的可能性；需先用独立 TDO 位序测试查清读回路径。当前板卡仍运行该候选 SRAM 位流，SERV HOLD 未确认。
- 记录：`build/jtag_sync_edgefix_logs/`。仿真通过与 SRAM 配置校验均未替代实板 USER1/USER2 协议验收；本次板级验收失败。

## USER1 TCK 前沿采样候选（2026-11-30）

- 将 USER1 扫描寄存器改为在 `i_jtag_tck` 上升沿直接采样 TDI 与 Capture/Shift、Update；不再把 TCK0 后观察到的 TDI 暂存到 `scan_tdi_pending`。结束 qualifier 拉低的前沿采入最后一位。
- 系统域继续消费原 `token_mailbox`/`token_valid`，RAM 与 Wishbone 路径未改；TCK 域通过 toggle 事件通知系统域。
- Verilator mode 0/1 定向验证通过：33 位计数、token/mailbox 相等、USER2 count=33，RAM continuation 返回 `0xA55AC33C` 和 `0x12345678`。mode 2 的 qualifier 延迟到退出边沿后才撤销，作为负向时序输入出现 34 位并失败。
- Gowin 综合/P&R 与位流生成通过：626 LUT、75 ALU、499 FF、9/10 BSRAM；TA1132 提示 TCK 未约束。位流尚未下载，板级及 GW_JTAG 原语真实相位未验证。当前板卡配置未改变。
- 复现脚本：`script/test_jtag_user1_word_loader_sync.ps1`；构建产物：`build/serv_gw_jtag_user1_tck_edge_20261130/tangnano4k/`。

## USER1 TCK 前沿采样候选板测（2026-11-30）

- 目标板 Tang Nano 4K / GW1NSR-4C，USB Debugger A / FT2CH channel 0；仅执行配置 SRAM Program and Verify。候选位流 SHA-256 `E8714A1BFA5167E9F55C4C08DC7846C45E55C1FBE2B4E7CF665A226AC156B7AE`，Programmer User Code=`0x0000A13D`。
- 配置后只读复查 IDCODE=`0x0100981B`、User Code=`0x0000A13D`。HOLD 诊断读到 USER2=`0x00`，未确认 SERV HOLD，自动脚本未发送 READ 或 RAM 写操作。
- 当前板卡仍加载该 SRAM 候选；Flash 与 SERV RAM 未写。无重试。日志：`build/jtag_sync_edgefix_logs/sram-program-20261130-132615.log`、`build/jtag_sync_edgefix_logs/read-mode-20261130-132615.log`。

## TCK 前沿采样候选计数实测（2026-11-30）

- 未重新配置；在当前 SRAM 候选上执行 10 次 USER2 计数读回。脚本只发送 HOLD 和零 USER1 token，不写 SERV RAM 或 Flash。
- HOLD 状态持续读到 `0x00`；计数为 64、65 交替，各 5 次。预期每扫描 33，实测失败；USER2 的低位状态也不符合 HOLD，不能确认 SERV 已挂起。
- 结果日志：`build/jtag_shift_count_logs/read-count-tck-edge-20261130.log`。计数属于 USER2 解码值，不代表已直接测得物理 TCK 边沿数。

## USER1/USER2 33 位通道实板闭环（2026-11-30）

- 阶段 1，定位起点：原下降沿候选对正常 33 位扫描稳定读到 USER2 计数 62（3 个独立会话、每会话 20 次）；变长扫描 31/32/33 位分别译出 58/60/62。34 位前置空位的 HOLD/RESUME 能双向切换状态，确认主机原本发送 33 位，而用户侧扫描起点错位。补位仅作诊断，最终协议仍为独立 33 位扫描。
- 阶段 2，修正输入：USER1 第一个可见 Capture/Shift 下降事件即进入 Shift 阶段；正常 33 位 HOLD/RESUME 实板有效。随后发现两字回读均左移一位，0x3B 分段采样与 0x39 整字节采样一致。
- 阶段 3，修正输出：USER1 分离 TDI 与 TDO 移位寄存器，TDO 提前装载并在同步 TCK 上升事件后推进；USER2 保持 TCK 域移位，首位提前旁路送出。串行 TDO 仿真通过；实板原诊断脚本 10/10 计数为 33，初始化 RAM 两字 `0x40000537`、`0x00050513` 正确。末端 `0x3FF0/0x3FF4` 两字写入并逐字读回 PASS，SERV 保持 HOLD。
- 阶段 4，正式工具：用当前位流内的闪灯程序生成 `.bin`，44 字节加载、逐字校验及 RESUME 用时 0.617 秒；扩展到完整 16 KiB 后，4096 字逐字校验 PASS、总用时 1.524 秒，达成 5 秒目标。最终 SERV 已恢复运行。输入文件和完整 CLI 日志在 `build/jtag_word_loader_cli_logs/`；精确文件名、位流哈希、Programmer 日志见 `known_failures.md`。
- 资源与限制：最终 27 MHz 位流综合/P&R 为 686 LUT、67 ALU、530 FF、9/10 BSRAM；跨 TCK/系统时钟路径仍有 STA 违例与 TA1132 未约束时钟警告，尚未完成 CDC 时序签核，也未验证 54 MHz。板测只写过配置 SRAM 和片内 SERV RAM，没有写 Flash。

## 阶段 9 补测：1-bit SERV 压缩指令 Dhrystone（2026-12-01）

- 使用当前 USER1 末位标记版 loader，构建 SERV W=1、`COMPRESS=1`、`WITH_CSR=0`、27 MHz 位流。Verilator SERV/JTAG RAM 集成仿真通过；Gowin Education V1.9.11.03 综合/P&R/位流生成通过，资源 804 LUT、43 ALU、461 FF、9/10 BSRAM，sys_clk Actual Fmax 48.767 MHz，仍有 TCK 未约束 TA1132 警告。位流 SHA-256 `29FDE4061B593ADA4237C8219A89FDC921BF2356642BC0B938FD5CE8BD029D27`。
- Dhrystone 2.1 固件 20,000 次，xPack GCC 15.2.0-1、`-O3 -march=rv32ic_zicsr -mabi=ilp32`，1,759 字节。反汇编确认存在 16-bit RVC 指令。三轮各自重装、逐字节校验 440 个 word 后运行，自检均 PASS；结果一致为 `0xA0A7FE46` / 547,880,518 周期。27 MHz 下为 20.291871 秒、985.616 Dhrystones/s、0.560965 DMIPS、0.0207765 DMIPS/MHz。
- 位流目录：`build/serv_gw_jtag_word_loader_marker_rvc_w1_27mhz_retry1_20261201/tangnano4k/`；固件：`build/dhrystone_rvc_width1_27mhz_20261129/dhrystone.bin`，SHA-256 `76AC7BBA4D2FF44287DC92AC50B167D3E51AFD750992C52C5C6299B1524B7B40`。集成仿真日志为 `build/jtag_word_loader_rvc_w1_27mhz_20261201/test.log`；三轮下载与跑分日志保存在 `build/jtag_word_loader_cli_logs/` 和 `build/dhrystone_logs/`。
- `script/tangnano4k_dhrystone_ram_result.py` 新增 `--cpu-hz`，默认维持 54 MHz，本轮传入 27 MHz。只写配置 SRAM 与 SERV 片内 RAM，未写 Flash；结果读取后 SERV 保持 HOLD。此前阶段 9 因旧版 USER1 回读错位未能跑分；采用后续修复 loader 后，本次实板基准与自检通过。
