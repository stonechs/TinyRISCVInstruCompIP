# GoWinJtagLoader 新 Agent 交接说明

> 可将本文件全文发给新 Agent，作为项目背景与执行约定。

## 项目目标

维护 `D:\2026work\GoWinJtagLoader`：Tang Nano 4K 板载 BL702 通过 FTDI/D2XX MPSSE 兼容接口，将 raw `.bin` 下载到 SERV 的 16 KiB 片内 RAM，并逐 word 读回校验。这里同时保留可复用的 USER1 JTAG loader RTL、Gowin `GW_JTAG` 适配、SERV 板级样例、PC CLI、测试和验证文档。

这是从 `D:\2026work\FPGASERV` 复制出的独立项目。后续工作以本目录为准；除用户明确要求外，不要修改源仓库、远程仓库或推送代码。

## 接手时先做

1. 查看本文件、根目录 `AGENTS.md`、`README.md`、`VERSION` 和 `doc/project_status.md`。
2. 运行 `git status --short`，保留工作区已有修改；不要假设前一位 Agent 的板卡状态或授权仍有效。
3. 按当前任务阅读 `doc/JTAG极简加载IP接口与使用说明.md`、阶段进展和 `doc/known_failures.md`。历史记录包含失败候选，不能把它们当作当前 RTL 或板级结果。
4. 先做静态检查/仿真；只有用户在当前对话明确授权后，才向板卡写配置 SRAM 或 SERV RAM。绝不写 Flash，除非用户明确要求。

## 设计基线

- 通用 RTL：`servant/jtag_user1_word_loader_core.v`、`jtag_user1_word_loader_ram.v`、`jtag_user1_word_loader_ip.v`。
- Gowin 前端：`servant/gw_jtag_user1_word_loader.v`，连接 `GW_JTAG` USER1/USER2；Tang Nano 4K/SERV 顶层是 `servant/servant_tangnano4k_word_loader.v`，共享 RAM 系统在 `servant/servant_jtag_ram_system.v`。
- 系统时钟采样实现：`servant/jtag_user1_word_loader_sync_ip.v`。当前优化移除了扫描计数器，使用 `last_sample_pending` 接收末位；修改时注意 Capture/Shift qualifier 与最后一位的时序。
- PHY 无关例子：`examples/jtag_user1_word_loader_ip_example.v`。通用 IP 不含 TAP、I/O、电平转换、RAM 或仲裁逻辑。
- 协议：独立 33-bit LSB-first USER1 scan；bit 32 标记控制/数据，控制字 opcode 在 `[31:24]`，24-bit byte address 在 `[23:0]`。命令为 `SET_ADDR=1`、`WRITE=2`、`READ=3`、`HOLD_SERV=4`、`RESUME_SERV=5`、`READ_DATA_END=6`。USER2 返回 8-bit 状态。详细字段和读写时序以接口说明书为准。
- PC 程序：`script/tangnano4k_jtag_word_loader.py`；依赖 `tangnano4k_d2xx_user1_scan.py`、`tangnano4k_gpio_jtag_loopback.py`。其 MPSSE 命令适配 Tang Nano 4K 板载 BL702，不可默认适用于普通 FTDI 或其他板。

## 主要命令

在项目根目录 PowerShell 执行：

```powershell
python .\script\test_tangnano4k_jtag_word_loader_cli.py
.\script\test_jtag_user1_word_loader_sync.ps1 -OutputDir build\sync_test
.\script\test_jtag_user1_word_loader_sync_matrix.ps1 -OutputDir build\sync_matrix
.\script\test_tangnano4k_jtag_word_loader_read.ps1 -OutputDir build\read_test
.\script\test_tangnano4k_jtag_word_loader_system.ps1 -OutputDir build\system_test -ServWidth 1 -ServCompress 1
```

板级工程需要 Gowin Education、FuseSoC/Edalize。可用 `fusesoc --cores-root . run --setup --target=tangnano4k servant` 展开工程；正式构建入口、参数和板测脚本见根目录 `README.md`。板测脚本会写配置 SRAM 和片内 RAM，并可能挂起/恢复 SERV；先确认用户授权和当前连接板卡。

## 已知验证状态

- 独立副本在 2026-12-01 做过 CLI 离线测试 5/5、USER1 marker 仿真、RAM readback 仿真、SERV W=1/RVC 系统仿真、Icarus 示例展开和 FuseSoC Tang Nano 4K setup，均通过。
- 复制自 FPGASERV 的历史板测记录：末位标记版对五种 16 KiB 数据模式及 `0x3FFC` 边界地址逐字读回通过；Dhrystone 有三轮结果。详细配置、哈希、日志位置见阶段档案。原 `build/` 日志和位流未复制，因此新 Agent 应区分“来源仓库历史记录”和“本目录重新验证”。
- 独立目录尚未重新运行 Gowin 综合/P&R，也没有在此项目副本上下载位流或测板。历史 P&R 有 TCK 未约束 TA1132 警告，不能宣称完成时序签核。
- CLI 每个 token scan 后固定插入 32 个 idle TCK，没有 host-side backpressure；USER2 overflow 是错误观测，不是发送等待机制。协议/边沿和 TDO 时序不要凭推测改动，先对照原语时序与现存测试。

## 项目记录与交付规则

- 将新的可复现问题和结论写入 `doc/known_failures.md`；长期状态写入 `doc/project_status.md`；架构接口改变时同步更新接口说明和样例。
- RTL 改动先跑定向仿真，再按目标检查 Gowin 综合/P&R 与实板，分别报告结果。
- 版本由本项目根目录 `VERSION` 管理。完成版本改动时依 `AGENTS.md` 更新 patch、仅本地提交、打 `vX.Y.Z` tag，并在 `dist/vX.Y.Z/` 保存排除 `build/`、`.git/` 和嵌套 `dist/` 的源码 ZIP、SHA-256、简短发布说明；不 push。
- 当前交接基线：版本 v0.0.2；初始源码提交 `229f9ce`、初始归档提交 `f6ccff6`、tag `v0.0.1`。后续提交与归档以 Git 实际状态为准。
