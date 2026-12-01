# Tang Nano 4K 单核 SERV JTAG 下载通路复盘总结

- 整理日期：2026-11-28
- 工程版本：FPGASERV v0.0.33
- 板卡：Sipeed Tang Nano 4K，GW1NSR-LV4CQN48PC6/I5；板载 USB Debugger / BL702；FPGA 用户扫描逻辑为 Gowin `GW_JTAG`
- 目标：不依赖额外 USB-UART、不写板载 Flash，通过板载 USB-JTAG 把 raw `.bin` 写入 SERV 的 16 KiB RAM、校验并启动。

## 结论

通路已打通。主机通过板载调试器的 FTDI D2XX/MPSSE 接口驱动 JTAG；FPGA 的 `GW_JTAG` 将 USER1 (`IR=0x42`) 交给 RAM 下载桥，USER2 (`IR=0x43`) 回传状态和软件邮箱。USER1 接收数据、经双时钟 FIFO 送到系统时钟域，再通过 Wishbone 风格接口写入 SERV 共用 RAM。PC CLI 逐帧等待 FPGA ACK，分段验证 RAM 后才发送 START。

这不是虚拟 COM 串口，也不是完整 RISC-V Debug Module/DTM。板上 USB 调试器负责把 USB 数据转为 JTAG 扫描；FPGA 内 USER1/USER2 逻辑负责接收帧、访问 RAM 和回送状态。加载 SERV `.bin` 不需要重新生成 FPGA 位流；只有 FPGA RTL 改变时才需要重新配置 FPGA。

## 通路与协议

```text
Windows CLI
  └─ D2XX / MPSSE → 板载 USB Debugger (BL702/FTDI 兼容)
       └─ JTAG TCK/TMS/TDI/TDO → Gowin GW_JTAG
            ├─ USER1 / IR 0x42 → 帧接收 → TCK/System FIFO → RAM Wishbone 口
            │                                        └─ 16 KiB SERV RAM
            └─ USER2 / IR 0x43 ← 64-bit 状态/软件邮箱扫描
```

USER1 帧由 12 字节 little-endian 头、可选 payload 和 CRC32 组成。头包含 `JR` 标记、协议版本、操作码、RAM byte address、长度和序号。操作码为 WRITE=1、VERIFY=2、START=3、HOLD=4。每个 WRITE 最多传 512 字节；输入映像写到 RAM 地址 0，短于 16 KiB 的部分由主机补零，防止旧映像尾部数据残留。FPGA 只有在 VERIFY 成功后才接受 START。

USER2 返回 64 位状态，包含签名 `0xB2`、版本、状态码、序号、长度及诊断字段。Dhrystone 固件运行结束后把通过标记和 timer 周期数写入 `0xC0000000` 软件邮箱；主机只读 USER2，不选择 USER1，因此不会把 SERV 按在复位状态。

## 阶段复盘：遇到的问题与处理

| 阶段 / 问题 | 现象或风险 | 处理与验证结论 |
| --- | --- | --- |
| 初步方案：把 USB COM 口当回传通道 | PC 出现 COM 口只说明 USB 调试器提供串口接口，并不表示 FPGA 内逻辑连接到了该 UART。板上没有额外 USB-UART 到 FPGA 用户逻辑的通道。 | 选择板载 USB-JTAG 的 D2XX/MPSSE 路径；用 Gowin `GW_JTAG` 用户寄存器传数据和状态。保留 `JTAGAsRegularIO: OFF`，这样专用 JTAG 和 Programmer 链路仍可用。 |
| 16 KiB 一次性 MPSSE 命令过大 | BL702 返回 `FA 66`，MPSSE 命令流失步，后续 JTAG/Programmer 操作可能需要 USB 重新枚举。 | 把 USER1 连续 Shift-DR 数据切成每批 1 KiB 的 `0x1B` bit-out 命令，批间保持扫描状态；每条命令总长低于调试器接收缓冲限制。16 KiB 数据/CRC 板测通过。 |
| MPSSE 命令格式/尾位边界错误 | `0x39` 需要 length 和 TDI 数据；漏字段会使命令错位。USER1 的末尾 TDI 位和帧结束标记若同周期采样，会导致帧错误。 | 固化命令编码；帧尾先置 `marker_pending`，延后一拍写 FIFO，确保最后数据位先入 FIFO。Verilator 和板上 16 KiB 重复加载验证通过。 |
| USER1 帧能到 FPGA，但解析报 BAD_FRAME | 初始 RTL 仿真通过，板上首帧却失败；调试状态证实 FIFO 收到完整帧字节和结束边界，但解析结果不一致。 | 保留板测诊断字段定位边界，修复尾标记时序后，主机对每帧等待 USER2 ACK。不能把 FTDI 主机写入成功当作 FPGA 收到成功。 |
| USER2 连续读状态异常 | 每次重新选择 USER2 后，FPGA 仍沿用上一次扫描的字节索引，返回的 64 位状态字节错位。 | 检测 USER2 新选择并把字节索引归零；主机一轮 MPSSE 事务读取完整 64 位。重复状态扫描和加载通过。 |
| 阶段 2 Gowin 综合缺少邮箱源文件 | 综合报 `unknown module servant_debug_mailbox`，因为隔离工程从旧 Tcl 源清单生成，未包含新增 RTL。 | 构建脚本显式把邮箱及当前 SoC/桥接 RTL 加到隔离工程；重新综合、P&R 成功。 |
| Dhrystone 结果不能从 USER1 读 | 选择 USER1 会让 CPU 进入 loader/HOLD 模式；邮箱跟着 CPU reset 清零，无法在停止 CPU 后读取结果。 | 将 mailbox 状态复用到 USER2；计时期间只读 USER2。计时结果在 CPU 继续运行时即可回读。 |
| 新 Dhrystone 映像单次全长 CRC 失败 | 32 个 WRITE 块均 ACK，但单次 16 KiB VERIFY 对新计时映像报 `0x84`。旧 Dhrystone 和 blinky 全长验证通过；新映像按 512 B 或 2 KiB 分段分别通过。 | CLI 默认以 2 KiB 分成 8 段，每段单独比对 FPGA CRC，全部通过才 START。该规避已在实板通过，单次全长 VERIFY 失败的 RTL 根因仍未确认。 |

## 实板验证结果

- 阶段 1 USER1 吞吐：16 KiB 数据/CRC 五轮通过，约 0.193–0.195 秒；这是扫描吞吐原型，不写 SERV RAM。
- 阶段 5 RAM 装载：确定性 16 KiB 映像三轮写入、全长 CRC VERIFY 和 START 通过，平均约 1.347 秒；短映像 `--no-start` 验证通过。
- 阶段 6 Dhrystone：RAM CRC 分 8 段全部通过；装载、VERIFY、START 为 1.635349 秒。20,000 次软件自检通过，timer 回读 539,560,712 周期；27 MHz 下 19.983730 秒、约 1,000.81 Dhrystones/s、0.5696 DMIPS、0.021097 DMIPS/MHz。重复测量周期数一致。
- 邮箱结果后重载 blinky 成功，证明清除 mailbox 后 USER1 下载链路仍能继续使用；随后又把 Dhrystone 装回板上。
- FPGA 配置位流和 SERV RAM 均只写易失 SRAM/片上 RAM；没有向板载 Flash 写入。
- Gowin P&R 报告仍有 TCK/延迟 TCK 未创建时钟的 TA1132 警告；没有完成 TCK 时序签核，不能把 P&R 通过等同于完整时序验证。

## 如何配置 FPGA 位流

只有 FPGA RTL 改变或板上没有 RAM bridge 位流时才需执行。当前可复现的阶段 6 位流：

```powershell
.\script\program_tangnano4k_sram.ps1 `
  -Bitstream 'build\serv_gw_jtag_ram_stage7_dhrystone_result\tangnano4k\impl\pnr\project.fs' `
  -Confirm:$false
```

该封装只调用 Gowin Programmer 的 SRAM Program and Verify 操作（operation 4），执行后应看到 `Verify success`。它不烧写 Flash。若要从源码重建当前位流：

```powershell
.\script\build_tangnano4k_jtag_ram_stage3.ps1 `
  -OutputDir 'build\serv_gw_jtag_ram_rebuild_20261128\tangnano4k'
```

构建脚本拒绝覆盖已存在的输出目录；新试验应换一个新的 `-OutputDir`。当前位流 SHA-256：`B8A2852EE2F94A91B573A1D9A9B7267175D226B81750E077167567D5F9797BB5`。该文件位于本机忽略目录 `build/`，长期归档的是版本源码 ZIP，不是 Gowin `.fs` 位流。

## 阶段中间结果索引

`build/` 是本机生成目录，已被 Git 忽略。旧诊断构建有多份，下面列出阶段记录使用的代表性候选；路径可用于检查日志和报告，不应把不同阶段的 `.fs` 混用。

| 阶段 | 代表性目录或文件 | 内容 / 使用方式 |
| --- | --- | --- |
| 0 需求与计划 | `dist/v0.0.27/`；`doc/TangNano4K单核SERV_JTAG_RAM装载需求分析.md`；`doc/TangNano4K单核SERV_JTAG_RAM装载实施计划.md` | 阶段基线源码快照和需求/方案决策。 |
| 1 USER1 吞吐 | `build/serv_gw_jtag_block_release_candidate/tangnano4k/impl/pnr/project.fs`；`build/jtag_block_benchmark_logs/` | 仅计数/CRC 的吞吐位流和多轮测速日志；不是 RAM 下载器。 |
| 2 RAM/CPU 互斥 | `build/serv_gw_jtag_ram_stage2_final/tangnano4k/` | 16 KiB RAM 与 CPU 控制的综合、P&R、报告和位流；阶段 2 位流尚无完整 USER1 数据桥。 |
| 3 USER1 RAM 桥 | `build/serv_gw_jtag_ram_stage3_final/tangnano4k/`；`build/jtag_ram_bridge_logs/` | 首版桥的 RTL/P&R 和实板 BAD_FRAME 诊断日志。 |
| 4 PC CLI | `script/tangnano4k_serv_load.py`；`script/tangnano4k_jtag_ram_protocol.py` | 主机下载器、帧构造、MPSSE 移位和 USER2 状态工具；该阶段 CLI 当时尚未实板成功。 |
| 5 实板下载 | `build/serv_gw_jtag_ram_stage5_frametail/tangnano4k/impl/pnr/project.fs`；`build/jtag_loader_logs/`；`dist/v0.0.32/` | 首个 16 KiB 实板 RAM 下载验收位流、运行日志和阶段源码快照。 |
| 6 自动计时 | `build/serv_gw_jtag_ram_stage7_dhrystone_result/tangnano4k/impl/pnr/project.fs`；`build/dhrystone_jtag_result/`；`build/dhrystone_logs/`；`dist/v0.0.33/` | 当前测试位流、仅本机的 Dhrystone 固件和计分日志、版本化源码快照。 |

版控源码归档位于 `dist/v0.0.27/` 至 `dist/v0.0.35/`。阶段 1–6 的长篇试验结论、命令、结果和提交号统一记录在 `doc/TangNano4K单核SERV_JTAG_RAM装载进展.md`；下载器和自动计时功能首次归档于 v0.0.33，本复盘文档首发于 v0.0.34，版本说明修订随 v0.0.35 归档。

## 如何下载并启动 `.bin`

前提：板载 USB Debugger 已连接；Gowin D2XX DLL 可从默认 Gowin Programmer 安装位置找到；FPGA 配置 SRAM 正运行含 USER1 RAM bridge 的位流。输入是从 SERV 地址 0 开始的 raw RISC-V `.bin`，不接受 FPGA `.fs` 位流，也不需要 COM 口。

```powershell
python .\script\tangnano4k_serv_load.py .\path\to\firmware.bin --channel 0
```

默认行为：使用 USB Debugger 通道 0、1 MHz MPSSE TCK；发送 HOLD、32 个 512 B WRITE 块、8 个 2 KiB VERIFY 范围，成功后发送 START；日志自动写到 `build/jtag_loader_logs/`。16 KiB 是 RAM 容量上限，短映像补零；大于 16 KiB 或空文件会被拒绝。运行 `--help` 查看完整参数。

常用选项：

```powershell
# 只写入并分段校验，保持 SERV 在复位状态
python .\script\tangnano4k_serv_load.py .\path\to\firmware.bin --no-start

# 调整 MPSSE JTAG TCK，例如 100 kHz；常规实板默认 1 MHz
python .\script\tangnano4k_serv_load.py .\path\to\firmware.bin --tck-hz 100000

# 将默认校验粒度从 2 KiB 调整为 512 B
python .\script\tangnano4k_serv_load.py .\path\to\firmware.bin --verify-chunk-bytes 512
```

Dhrystone 计时固件运行后，通过 USER2 自动读回并计算成绩：

```powershell
python .\script\tangnano4k_dhrystone_result.py `
  --timeout 90 --cpu-hz 27000000 --iterations 20000
```

结果日志自动写到 `build/dhrystone_logs/`。该工具只轮询 USER2，不会选择 USER1、复位 CPU 或重新配置 FPGA。分段 RAM CRC 诊断命令如下；它会先 HOLD SERV，再按指定范围验证当前 RAM 内容：

```powershell
python .\script\tangnano4k_ram_crc_probe.py .\path\to\firmware.bin --range-bytes 512
```

## 相关代码、文档和中间结果

| 内容 | 路径 / 说明 |
| --- | --- |
| 总体需求 | `doc/TangNano4K单核SERV_JTAG_RAM装载需求分析.md` |
| 分阶段计划 | `doc/TangNano4K单核SERV_JTAG_RAM装载实施计划.md` |
| 阶段日志及版本提交 | `doc/TangNano4K单核SERV_JTAG_RAM装载进展.md` |
| 已知失败与规避 | `doc/known_failures.md` |
| PC RAM 下载 CLI | `script/tangnano4k_serv_load.py` |
| USER1/USER2 帧协议 | `script/tangnano4k_jtag_ram_protocol.py` |
| Dhrystone 自动计时回读 | `script/tangnano4k_dhrystone_result.py` |
| RAM 分段 CRC 诊断 | `script/tangnano4k_ram_crc_probe.py` |
| SRAM 位流编程封装 | `script/program_tangnano4k_sram.ps1` |
| Gowin RAM bridge 构建 | `script/build_tangnano4k_jtag_ram_stage3.ps1` |
| 当前 stage7 位流 | `build/serv_gw_jtag_ram_stage7_dhrystone_result/tangnano4k/impl/pnr/project.fs`（只在本机 `build/`） |
| 最终 Dhrystone RAM 下载日志 | `build/jtag_loader_logs/load-20261128-094352.log` |
| 最终 Dhrystone 分数日志 | `build/dhrystone_logs/result-20261128-094354.log` |
| 邮箱非零后 blinky 重载日志 | `build/jtag_loader_logs/load-20261128-094342.log` |
| 最终 Gowin SRAM 编程日志 | `build/programmer_logs/tangnano4k-sram-20261128-093232.log` |
| 阶段 1 吞吐日志 | `build/jtag_block_benchmark_logs/` |
| 阶段 6 功能源码快照 | `dist/v0.0.33/FPGASERV-v0.0.33-source.zip`，SHA-256 见同目录 `SHA256SUMS.txt` |
| 复盘文档源码快照 | `dist/v0.0.34/FPGASERV-v0.0.34-source.zip`，SHA-256 见同目录 `SHA256SUMS.txt` |
| 复盘版本修订源码快照 | `dist/v0.0.35/FPGASERV-v0.0.35-source.zip`，SHA-256 见同目录 `SHA256SUMS.txt` |

注意：`build/` 被 Git 忽略，里面的 `.fs` 位流、运行日志和本次 Dhrystone 固件/构建文件是本机实验产物，不在源码 ZIP 中。USER1/USER2 RTL、PC 下载工具、计分工具、分段校验诊断脚本和文档则已纳入 v0.0.33。Dhrystone 自动计时固件本身的生成源和构建脚本尚未归档进仓库。

## 版本与验证记录

- 阶段 5 RAM 下载验收提交：`47df357`；阶段 6 USER2 自动计时提交：`fc37165`。
- JTAG 下载/计时功能版本 tag：`v0.0.33`，指向版本元数据提交 `75f85e3`。本复盘文档的归档版本 tag：`v0.0.34`，指向归档提交 `4e7fcc8`；以上均为本地 tag，未 push。
- v0.0.33 功能源码 ZIP SHA-256：`23F3FE9CAC7858591A8D1151649936283F4C6CEC47223FB9F0D68DAC0471211B`；v0.0.34 文档源码 ZIP SHA-256：`6C2C21F38D0E874DC9277A2DA21C6CDECDD6B43D27E9494548EB97B05BEEFD15`。
- 当前本地版本为 v0.0.35；该 tag 指向本次最终版本元数据提交，未 push。v0.0.35 修订快照 SHA-256：`913C228E95C72545ADCECA31EB72B3234D59EDEC2877490759F69C293130D308`。
- Verilator `jtag_user1_ram_bridge_tb` 通过；Python 3.12.10 的三个主机脚本 `py_compile` 与 `--help` 检查通过；Gowin Education 1.9.11.03 综合、P&R、位流生成及 SRAM Program and Verify 通过。
- 工作树当时已有的未跟踪 `impl/`、`ref/`、`upstream/`、`sw/tangnano4k_gpio_on.hex` 和 `__pycache__/` 保持未提交。
