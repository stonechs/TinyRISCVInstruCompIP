# 项目状态

## 副本来源与范围

- 2026-12-01 从 `D:\2026work\FPGASERV` 复制整理；源项目版本为 v0.0.55；此独立项目初始版本为 v0.0.1。
- 包含通用 USER1 loader RTL、Gowin `GW_JTAG` 适配、Tang Nano 4K/SERV 集成、FuseSoC core 元数据、PC D2XX/MPSSE CLI、testbench、仿真与压力测试脚本、接线示例和 44 字节 blinky 样例。
- `rtl/` 与 `servile/` 是此板级示例和集成仿真需要的 SERV 源码快照；文件许可信息见根目录 `LICENSE`。
- 原仓库 `build/` 中的位流、工具日志和临时产物未复制。文档中的原验证结果是历史记录，不能替代在本目录重新构建/测试。

## 当前可用入口

- 接口和协议：[`JTAG极简加载IP接口与使用说明.md`](JTAG极简加载IP接口与使用说明.md)
- 无厂商集成示例：[`../examples/jtag_user1_word_loader_ip_example.v`](../examples/jtag_user1_word_loader_ip_example.v)
- 板级顶层：[`../servant/servant_tangnano4k_word_loader.v`](../servant/servant_tangnano4k_word_loader.v)
- PC CLI：[`../script/tangnano4k_jtag_word_loader.py`](../script/tangnano4k_jtag_word_loader.py)
- 运行命令：根目录 [`README.md`](../README.md)

## 验证状态

- 源项目记录的 2026-12-01 USER1 末位标记定向 Verilator 仿真通过；最终位流对五种完整 16 KiB 数据模式和最高 RAM 地址 `0x3FFC` 做过板级逐字读回验证。结果详见 [`TangNano4K单核SERV_JTAG_RAM装载进展.md`](TangNano4K单核SERV_JTAG_RAM装载进展.md) 与 [`known_failures.md`](known_failures.md)。
- 源项目记录的 1-bit SERV、压缩指令、27 MHz Dhrystone 三轮实板测量和 16 KiB 下载测试也保留在进展文档中。
- 2026-12-01 在本独立副本内重新验证：PC CLI 离线测试 5/5 通过；USER1 末位标记 Verilator 仿真通过；RAM read/continuation testbench 通过；SERV W=1、COMPRESS=1 系统集成仿真通过；通用例化示例 Icarus elaboration 通过；FuseSoC `--cores-root . run --setup --target=tangnano4k servant` 成功展开 Gowin 工程输入。
- 2026-12-01 在本副本目录重新完成样例 Gowin 构建：SERV W=1、COMPRESS=1、CSR=0、27 MHz、JTAG 同步采样开启。`JTAG_TCK_DELAY_STAGES=8` 只是参数值；同步采样分支不实例化 LUT 延迟链。综合层级报告中 `jtag_loader` 累计 201 LUT、203 FF；其中 `system_clock_sampler.loader_ip` 含 RAM controller 累计 201 LUT、203 FF。整机 P&R 报告为 804 LUT、43 ALU、461 FF、9/10 BSRAM。原默认安全位开启，Operation 4 因而无法校验；现已在构建脚本加入 `-SecurityBit` 参数并默认关闭。关闭安全位重建的位流位于 `build/handoff_sample_w1_rvc_27mhz_security_off/tangnano4k/`，SHA-256 `0295B4E7A17DA49F7C1325EED7B970DDD078FD4AC765E0A0F0723BB3B2634396`。Programmer SRAM Program and Verify 通过；新建板级 JTAG 冒烟脚本覆盖地址 `0x0000` 与 `0x3FF0..0x3FFC` 的 8 个环回模式，先保存并恢复原 RAM 内容，USER2 状态及 SERV 恢复均通过，耗时 1.010 秒。随后 `samples/blinky.bin` 下载 11 个 word 并逐 word 读回匹配，用时 0.606 秒。P&R 仍报 TCK 未约束 TA1132，未作时序签核；只写配置 SRAM 和 SERV RAM，未写 Flash。日志和安全位失败记录见 [`known_failures.md`](known_failures.md)。
- 新增 [`Agent交接说明.md`](Agent交接说明.md)，供后续 Agent 接手时快速了解目录、约束和验证基线。
- 2026-12-01 按 [`Gowin Jtag loader resource optimization.md`](Gowin%20Jtag%20loader%20resource%20optimization.md) 实施 USER2 扫描宽度（默认 8）、RAM 内部 word address（默认 16 位）及 USER1 单缓冲/忙时丢新帧溢出处理。定向仿真覆盖 USER2 宽度 8/33、word address 宽度 12/16、延迟 ACK 下 RESUME 丢帧；系统集成仿真通过。Gowin 27 MHz W=1/RVC 构建后 loader 为 124 LUT、131 FF（基线 201/203），整机 P&R 为 736 LUT、389 FF。初始优化构建有 TA1132 TCK 未约束警告；之后已由构建脚本加入可配置 TCK 约束并完成独立重建，详情见下条。优化前 Git tag：`pre-resource-optimization-20261201`。
- 2026-12-01 TCK 约束功能：构建脚本新增 `-JtagTckMHz`（默认 1 MHz，源自 CLI 请求的名义 TCK，物理引脚频率未测量），新位流位于 `build/optimization_final_w1_27mhz_tck1_retry/tangnano4k/`，SHA-256 `C814EE473992704D6E73C876693F205BCC7535EA9647EFD04A5FAF4F91DD684D`。P&R 日志不再有 TA1132；STA 报告 3 个 setup、30 个 hold 违规端点，代表性违规落在 `sys_clk` 到 `jtag_tck` 的状态同步器首级，最差 setup -5.765 ns、hold -2.112 ns。综合还报告 `$display` 仿真语句被忽略（EX3858）及未使用 `servile_mux` 实例被优化移除（NL0002）；两项不影响当前实现功能，是否消音可单独决定。新位流尚未上板验证，不能视作时序签核。功能点说明见 [`TCK时钟约束功能点详细修改说明书.md`](TCK时钟约束功能点详细修改说明书.md)。
- 2026-12-01 统一默认系统时钟为 27 MHz：Gowin 构建脚本、直接 FuseSoC Tang Nano 4K 顶层和基础 SDC 均改为 27 MHz；脚本显式 `-SysClockMHz 54` 覆盖仍可用。省略 `-SysClockMHz` 的 W=1/RVC/JTAG同步构建已完成 P&R，报告 `sys_clk=27.000 MHz`、Actual Fmax 49.132 MHz，位流 SHA-256 `AC0851475860798811F8B1E1E15EECF095813D0A3D4AA7A45E0EF84F7D9B9D0C`。另行显式 54 MHz 构建成功，报告 `sys_clk=54.000 MHz`。两份新位流都尚未上板验证。说明见 [`默认构建系统时钟27MHz功能点详细修改说明书.md`](默认构建系统时钟27MHz功能点详细修改说明书.md)。
- 2026-12-01 优化版完成 Tang Nano 4K 实板验证：GW1NSR-4C SRAM Program and Verify 通过；USER1 冒烟测试在 `0x0000`、`0x3FF0..0x3FFC` 读写 8 words，保存并恢复原数据，耗时 1.121 秒；随后将自动生成的 16 KiB/4096-word 图样写入 SERV RAM 并逐字读回一致，耗时 1.739 秒，SERV RESUME 状态确认成功。位流 SHA-256：`3F51FDB587CFE2ACFC4FFF78546B1B16C96DC60447DE3A31351E5F4881FCE7DF`。日志：`build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-101700.log`。该验证是功能板测，不构成 TCK 时序签核；未写 Flash。
- 初始 P&R 曾有 TCK 时钟未约束 TA1132；当前独立重建已约束名义 1 MHz TCK，但仍有跨时钟 setup/hold 违规待按 CDC 结构处理。实板功能验证不能视作完整 STA 签核。

## 遗留事项

- 本副本的板级下载依赖 Gowin IDE/Programmer 与 D2XX DLL；默认 Windows 路径需要按本机安装情况调整。
- `jtag_user1_word_loader.core` 是通用 RTL IP，不包含 TAP、I/O、电平转换、RAM 或仲裁器。
- 现有 PC CLI 面向 Tang Nano 4K 板载 BL702 的 MPSSE 兼容行为；不能直接假定适用于任意 FTDI/JTAG 控制器。

- 2026-12-01 USER1 RAM 读回缓存优化：系统同步 IP 将 RAM controller `BUFFER_READ_DATA` 设为 0，在下一次 USER1 Capture/Shift 时直接把 SERV RAM 当前地址的输出采入既有 33 位扫描寄存器；读 ACK 后暂不递增地址，Capture 采样时才递增，RAM 输出不增加保持逻辑；通用 TCK 域 IP 保持默认 32 位缓存。27 MHz P&R 层级资源：RAM controller 53→21 FF、46→45 LUT；jtag_loader 131→99 FF、124→123 LUT；整机 389→357 FF、739→732 LUT。位流 SHA-256 `71DF4C7BB5B6692CA143628972CEAAC00155FC72440E7AE25458A105933549DA`，无 TA1132 未约束 TCK 警告。RAM 两种地址宽度和通用 USER1 读回仿真通过；系统同步仿真仍失败于扫描 token 右移一位（期望 `0x104000000`、实际 `0x102000000`），Update-DR 标记滞留已作单独收尾修正。该同步读回方案尚未板测，暂不验证该位流到板上。功能点说明见 [`USER1读回缓存移入扫描寄存器功能点详细修改说明书.md`](USER1读回缓存移入扫描寄存器功能点详细修改说明书.md) 和 [`USER1 Update-DR最终采样同步收尾功能点详细修改说明书.md`](USER1%20Update-DR最终采样同步收尾功能点详细修改说明书.md)。

## 2026-12-01 补充：USER1 token 对齐与 RAM Capture 后递增已定位并修复

- USER2 宽度 8/33 的同步测试曾报告期望 token `0x104000000`、实际收到 `0x102000000`。逐拍追踪发现 `scan_phase` 尚为 `SCAN_SHIFT` 时，Update-DR 上升沿满足旧移位条件；事件状态为 `capture_shift_sync_sys=0`、`update_sync_sys=1`，因此 payload 被额外右移一位。修复为仅在 Capture/Shift 有效且 Update 未到达时推进移位寄存器。Capture/Shift 有效期间的首个上升沿是正常 TDO 推进，未跳过。
- 独立的 `last_sample_pending` Update-DR 收尾处理仍保留。修复后 USER2 宽度 8/33 的 token 对齐测试均通过，`0x104000000` 原样接收。
- 移除 32 位读缓存后，RAM 地址不能在 ACK 时立即递增：SERV RAM 输出在 CYC 空闲时仍自由跟随地址。按用户要求不新增 RAM 输出保持；读 ACK 设置 pending，下一次被接受的 Capture 先采当前地址输出、同拍启动递增。连续读回和地址断言通过。
- 最终 27 MHz P&R 位流：`build/capture_increment_final27/tangnano4k/impl/pnr/project.fs`，SHA-256 `C9DF0D3B3ABCEC66B1261066F330A0B3597A7BE01F7C9349CC2AC736F012B20F`；整机 358 FF、741 LUT、9 BSRAM。最终位流尚未上板，因此记录只确认仿真和 P&R。
- 对照优化前标签 `pre-resource-optimization-20261201` 的原始同步测试（2026-12-01）：旧版在当前收尾刺激下因 `last_sample_pending=1`、mailbox 未提交而失败，不是成功收到错误 token；pending 收尾修复后错误才变为可见的 `0x104000000→0x102000000`。这不是 RAM 缓存优化导致的移位变化。此前实板是否命中同样时序尚无 A/B 证据。
- 2026-12-01 最后一位时序复核：主机第 33 位在 TMS=1 的最后移位上升沿发送，Update 随后才发生。原 Capture/Shift qualifier 门控在该沿后立即撤销 qualifier 的仿真中漏移一位（`0x104000000→0x108000000`）；已改为仅以同步 Update 排除随后非移位上升沿。USER2 8/33 位的 qualifier 默认及提前撤销仿真均通过，负时序 `deassert_mode=2` 未通过。最终 27 MHz P&R 为 358 FF/711 LUT/9 BSRAM，位流 SHA-256 `29EBB7EAE7C48A27BCF2E6E71D0D381357FEED105073956B0604894FD6774D43`，尚未上板。
- 2026-12-01 最终位流实板结果：SHA-256 `29EBB7EAE7C48A27BCF2E6E71D0D381357FEED105073956B0604894FD6774D43`，SRAM Program/Verify 通过；`0x0000` 与 `0x3FFC` 等 8 word 冒烟保存恢复通过（1.065 秒）；16 KiB/4096 word 逐字读回通过（1.557 秒），SERV RESUME 成功。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-125406.log`。未写 Flash。`deassert_mode=2` 仿真中 token 正确但 HOLD 未执行；真实 GW_JTAG 对应 qualifier 延时尚无波形证据。
- 2026-12-01 USER1 最后一位根因修正：用户指出 Update 不能作为移位门控后，定位到 `SCAN_SHIFT` 在最后 qualifier 已撤销的 TCK 下降事件读取旧 pending=0，漏掉末位完成；已直接在该下降事件检查 qualifier 并进入 `SCAN_COMPLETE`，撤销所有新增移位门控。USER2 8/33 的 qualifier 默认/提前撤销仿真均 PASS；延迟撤销 mode2 未通过，真实 GW_JTAG 对应时序待确认。最终 27 MHz P&R 358 FF/727 LUT/9 BSRAM，位流 SHA-256 `C998741B76DA8F6C9B51C674FB84C46973FE8B2BB06657C0673F81EEE373232B`；SRAM Verify、8 word 冒烟、16 KiB 逐字读回实板均 PASS，日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-130238.log`。未写 Flash。
- 2026-12-01 USER1 末位 pending 精简：`SCAN_SHIFT` 在 qualifier 撤销后的首个 TCK 下降事件直接接收最终位，故删除冗余 `last_sample_pending` FF、置位逻辑及 bench 内部引用；TCK 上升移位不依赖 Update 或 qualifier 门控。USER2 8/33 × qualifier 默认/提前撤销四组仿真均 PASS；延迟撤销 mode2 未通过，真实 GW_JTAG 时序待确认。默认 27 MHz P&R loader 99 FF/129 LUT、整机 357 FF/749 LUT/9 BSRAM；位流 SHA-256 `DB79E0D1BA0B227DE5C0900C25E0C9F043D77F4EEDC6F3726BB1EA37A660912A`。实板 SRAM Verify、8 word 冒烟、16 KiB 逐字读回均 PASS，日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-135215.log`，未写 Flash。
- 2026-12-01 Update/SCAN_SHIFT 逐拍断言：bench 在每个系统时钟上升沿检查同步 Update 与本地 SCAN_SHIFT 重叠。USER2 8/33 × qualifier 默认/最后有效上升沿后立即撤销四组完整仿真均 PASS、无重叠；仅延迟到 Exit1→Update 后撤销的 mode2 在 t=14.643 μs 触发断言，`tck_rise=1`、`capture_shift_sync=0`、`update_sync=1`、`scan_phase=SHIFT`。这是 bench 注入的迟撤销时序；真实 GW_JTAG 是否产生同样组合仍需测量。断言只改 bench，DUT 位流不变。
- 2026-12-01 用户更正 mode 2 定义：qualifier 延迟到 Exit1-DR→Update-DR 上升沿之后撤销在真实 GW_JTAG 时序中不可能发生；mode 2 仅是人工故障注入，不是待支持或待测量的硬件边界。此前为该用例尝试的 `!update_sync_sys`/qualifier 移位门控已全部撤销。有效时序的 mode 0/1 四组仿真与最终位流板测结果保持通过。
- 2026-12-01 最新实板复测：当前 `build/no_pending_final27/tangnano4k/impl/pnr/project.fs` 的 SHA-256 为 `DB79E0D1BA0B227DE5C0900C25E0C9F043D77F4EEDC6F3726BB1EA37A660912A`；Tang Nano 4K SRAM Program/Verify 成功。USER1 冒烟覆盖 RAM `0x0000` 和最终字 `0x3FFC` 等 8 word，保存/恢复原 RAM 内容、HOLD/READBACK/RESUME 均通过（1.107 秒）；随后 16 KiB/4096 word 逐字读回匹配并 RESUME（1.500 秒）。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-140412.log`。仅写配置 SRAM 和 SERV RAM，未写 Flash。
