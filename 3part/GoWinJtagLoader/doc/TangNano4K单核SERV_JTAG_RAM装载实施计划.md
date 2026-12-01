# Tang Nano 4K 单核 SERV JTAG RAM 装载实施计划

- 日期：2026-11-27
- 目标：通过板载 USB-JTAG 将原始固件 `.bin` 装入单核 SERV 的 16 KiB RAM，并由 PC CLI 校验、启动。
- 初步性能要求：16 KiB 连续映像写入 RAM 不超过 5 秒；验证耗时单独记录，最终确认是否纳入 5 秒端到端门槛。
- 技术路线：USER1 专用块装载器。逐字节单独扫描不作为合格实现；采用分块/连续移位、地址自动递增及 FPGA 缓冲。
- 状态：阶段 0–5 的 RAM 装载验收已完成；阶段 6 已通过 Dhrystone 实板自动计时；阶段 7 正在评估 JTAG 桥资源，当前完整桥 1158 LUT，目标 200 LUT 尚未达成。

## 阶段与验收关口

| 阶段 | 目标 | 交付物 | 验证关口 |
| --- | --- | --- | --- |
| 0. 需求与计划基线 | 固定 `.bin` 格式、容量、时限、方案决策和阶段顺序。 | 需求分析、实施计划、进展档案。 | 文档差异检查通过；范围和验收条件可追溯。 |
| 1. USER1 吞吐原型 | 不接 SERV RAM，测试 16 KiB 块传输到 FPGA 接收端/计数器/CRC。 | USER1 块协议、D2XX 吞吐工具、测试位流、原始日志。 | 数据完整性通过；16 KiB 写入完成不超过 5 秒。失败则先优化或重新选择 PHY，不进入 RAM 集成。 |
| 2. 16 KiB RAM 与 CPU 控制 | 扩展 RAM、外接内存口、实现 CPU 保持复位和主设备互斥。 | RAM/fabric RTL、映射说明、综合/P&R 报告。 | 仿真通过；目标器件 P&R 成功且 BSRAM/LUT/FF 可接受。 |
| 3. USER1 RAM 块桥 | 实现 CDC、块收发、顺序写读、ACK、错误/中止处理。 | 可综合 RTL、协议仿真和总线仿真。 | 确定性 16 KiB 测试映像写入并由 FPGA 回读 CRC；尾部 byte lane、坏 CRC、未验证启动拒绝通过。实板验证留到阶段 5。 |
| 4. PC CLI | 实现 Windows `.bin` 加载、校验、启动、进度和日志。 | `script/` CLI、使用说明、自动化调用脚本。 | 正常、异常、超时、越界和重试用例均返回正确状态。 |
| 5. 板级验收 | 在 FPGA 位流不变时重复装载映像并启动。 | 最终位流、CLI、板测脚本、日志及阶段总结。 | 16 KiB 数据正确；写入/校验/启动 ≤5 秒；至少 3 轮通过；IDCODE 与 Programmer 重配置正常；失败时 CPU 留在复位。应用程序实际运行行为另行观测。 |
| 7. JTAG 桥资源压缩 | 分项测量 LUT 并实现保留功能的 ≤200 LUT 桥接方案。 | 可复现消融脚本、分阶段资源报告、压缩后的可用 RTL。 | Gowin 报告 ≤200 LUT；USER1 写入 RAM、RAM CRC 回读、USER2 状态回传、CPU HOLD/START 仿真通过；必要时完成板级 16 KiB 装载复验。 |

## 阶段状态

- 阶段 1 已完成：USER1 连续数据扫描、FPGA 字节计数/CRC32、USER2 状态回读均在 Tang Nano 4K 实板验证。五轮 16 KiB 数据与 CRC 均匹配；传输时间约 0.19 秒。详细证据见 [`TangNano4K单核SERV_JTAG_RAM装载进展.md`](TangNano4K单核SERV_JTAG_RAM装载进展.md)。
- 阶段 1 是链路吞吐原型，不向 SERV RAM 写入；16 KiB RAM 扩容、CPU 控制和地址映射仍属于阶段 2。
- 阶段 2 已完成：SERV 外接 16 KiB 程序 RAM、USER1 模式保持 CPU 复位、loader 与 CPU 独占 RAM 端口。全容量写读与 CPU 启动仿真通过，Gowin P&R 成功并使用 9/10 个 BSRAM。阶段 2 起始位流未接入块接收器。
- 阶段 3 已完成 RTL/仿真关口：USER1 帧接收、TCK/system-clock FIFO CDC、RAM 分块写、RAM 回读 CRC32、USER2 状态和显式 START 已实现；16 KiB 帧、尾字节 lane、CRC 错误和未校验启动均通过 Verilator。目标器件 P&R 通过。实板 SRAM 加载位流可下载并 Verify success，但 D2XX 发完整块后 FPGA 报 BAD_FRAME，尚未实板证明 RAM 正确；详见进展档案和 known_failures。阶段 3 成果不可视为可用板级加载器。
- 阶段 5 已完成板级装载验收：修正 USER2 每次选择时字节索引归零，并延后一拍写入 USER1 帧尾标记以接收最后数据位；脚本 `script/test_tangnano4k_serv_load.ps1` 连续加载 16 KiB 映像 3 轮，RAM CRC 匹配、VERIFY 和 START 均通过，端到端 1.34 秒左右。板上位流仍有 TCK 未约束警告；只验证 SERV 收到 START，没有独立证明任意应用固件的运行行为。
- 阶段 6 已完成一次自动基准跑分：通过 USER2 读取 SERV 软件邮箱，不切 USER1、不复位 CPU。20,000 次 Dhrystone 自检 PASS，计时 539,560,712 周期；结果与复现细节见进展档案。Dhrystone 映像单次 16 KiB VERIFY 曾报 CRC 错误，但 2 KiB 分块全部验证通过；PC CLI 现默认分 8 段验证后才 START。
- 阶段 7 已完成第一轮资源消融：详见 [`TangNano4K_JTAG_LUT分解实验.md`](TangNano4K_JTAG_LUT分解实验.md)。完整 JTAG 核心 1158 LUT；CRC/USER2 消融版本仍需 469 LUT，且不具备完整下载功能。下一步重点是让 VERIFY CRC 迭代化并减少跨时钟状态同步。

## 阶段执行规则

1. 每阶段开始前记录起始 Git 状态、目标文件和验证命令；保留任务前的无关变更。
2. 每阶段结束写入 [`TangNano4K单核SERV_JTAG_RAM装载进展.md`](TangNano4K单核SERV_JTAG_RAM装载进展.md)，记录成果、命令、工具版本、日志、验证结果、遗留风险和本地提交号。
3. 只有验证通过且变更范围清楚时，才创建该阶段本地提交；每阶段单独提交，不自动 push。
4. 硬件加载只用 FPGA SRAM，不写板载 Flash。任何下载脚本必须明确区分 FPGA 位流下载和 SERV RAM 装载。
5. 仿真、综合/P&R、时序和实板验证分开报告。阶段 1 的 USER1 吞吐成功不等于 SERV RAM 装载、CPU 启动已验证。

## 当前决策

- PC 输入：现有 RISC-V `objcopy -O binary` 原始 `.bin`，默认从 byte address `0x0000` 装载；FPGA 位流 `.fs` 不作为输入。
- RAM：总容量 16 KiB，地址 `0x0000–0x3FFF`；目标器件资源可实现性需单独由 Gowin P&R 确认。
- 流程：保持 CPU 复位 → 传输并写 RAM → 校验 → 启动。
- 方案：先做 USER1 批量装载；若阶段 1 实测仍不能达标，暂停后重新评估 JTAGBone/PHY。
