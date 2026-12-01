# 已知失败与规避记录

## 2026-12-01：独立副本样例位流 SRAM 校验失败

- 位流：`build/handoff_sample_w1_rvc_27mhz/tangnano4k/impl/pnr/project.fs`，SHA-256 `BE641381C45ED66E9FB97E27628C5ADEE19A75A044C9692143E5C62825853E38`；配置 GW1NSR-LV4CQN48PC6/I5，SERV W=1、COMPRESS=1、CSR=0、27 MHz。
- 使用 Programmer Operation 4（SRAM Program and Verify）、Gowin USB Cable(FT2CH) channel 0，2.5 MHz 首次执行和 0.5 MHz 重试均报告 `Verify Failed`。两次日志都返回 User Code=`0x0000AF79`；随后只读 Operation 0 得到 IDCODE=`0x0100981B`、相同 User Code。读回标识与本次目标位流一致，但不能替代完整 SRAM 校验通过。
- `script/test_tangnano4k_jtag_word_loader_board.ps1` 在 Programmer 校验失败时按设计停止，因此没有执行 `blinky.bin` 下载或 SERV RAM 读回；未写 Flash。板上 RAM loader 功能尚未验证，当前配置 SRAM 的完整正确性也未确认。
- 日志：`build/jtag_word_loader_cli_logs/board-program-20261201-091038.log`、`board-program-retry-20261201-0p5mhz.log`。
- 根因及解决（2026-12-01）：生成目录的 `device.cfg` 为 `security_bit_enable=true`，`.fs` 标记 `SecurityBit: ON`。Gowin 文档规定此位打开后 SRAM 内容不可回读/校验。构建脚本现显式设置 `set_option -bit_security`，新增 `-SecurityBit` 参数并默认关闭；关闭后重新构建的位流 Operation 4 Verify success。随后 `samples/blinky.bin`（44 字节、11 words）JTAG 下载及逐 word 读回通过，USER2 HOLD=`0x10`、WRITE=`0x30`、READBACK=`0x10`、RESUME=`0x00`，总用时 0.600 秒。日志：`build/jtag_word_loader_cli_logs/board-program-20261201-091641.log`、`board-load-20261201-091641.log`。未写 Flash。
- 版本冒烟测试（2026-12-01）：新增 `script/test_tangnano4k_jtag_word_loader_smoke.py`，并接入板级测试 PowerShell 流程，在配置 SRAM 校验成功后立即运行。脚本备份并恢复 0x0000 与 0x3FF0 两段共 8 个 RAM word；覆盖 0、全 1、交替位、边界位数据，验证地址递增、USER2 状态、最高 word 地址 `0x3FFC` 和 SERV HOLD/RESUME。安全位关闭位流实际执行冒烟测试通过，耗时 1.010 秒；随后 44 字节 blinky 再次加载读回通过，用时 0.606 秒。完整日志：`build/jtag_word_loader_cli_logs/board-program-20261201-092514.log`、`board-smoke-20261201-092514.log`、`board-load-20261201-092514.log`。未写 Flash。

## 2026-11-29：HOLD/RESUME 后 Dhrystone 自检失败（根因已定位）

- 范围：Tang Nano 4K、单核 `servant_jtag_ram_system`、`WITH_CSR=0`、16 KiB SERV RAM；Dhrystone 2.1 固件 20,000 次。板级 PLL 输出为 54 MHz；邮箱在 RAM `0x3FFC`。
- 现象：首轮 Dhrystone 自检通过，邮箱 `0xA0290B08`、周期数 539,560,712。读回时 HOLD，再 RESUME 不重写 RAM；第二轮得到 `0x203D2E5A`（自检失败，540,880,474 周期），失败项为 `Ptr_Glob->variant.var_1.Int_Comp != 17`。
- 根因：固件链接脚本只把 `.bss*` 和 `COMMON` 纳入 `__bss_start..__bss_end`，漏掉 RISC-V 小数据段 `.sbss*`（以及 `.scommon`）。`Ptr_Glob`、Dhrystone 静态状态和 malloc 的静态堆游标位于该清零区间之外。首次上电时这些 RAM 字恰好为零所以通过；HOLD/RESUME 保留 RAM，启动代码重跑但没有清掉这些小 BSS 状态，第二次 malloc 返回空指针，随后结构体自检失败。故障在固件链接/启动初始化范围，不是 JTAG RESUME 命令或 SERV RAM 写回通路。
- 证据：原链接脚本构建的板上诊断固件在失败后读到 `MAIN_ENTRIES=2`、`MALLOC_CALLS=4`、`MALLOC_USED=0x60`、`PTR_GLOB=0`、`FAIL_CODE=7`。仅在忽略目录诊断链接脚本中加入 `.sbss*`、`.scommon`，把这些符号纳入 BSS 清零范围后，同一板上连续两轮均得到 `0xA0290B08`、`FAIL_CODE=0`，指针有效且 `Ptr_Glob.Int_Comp=17`。诊断映像在首轮前经 USER1 完整逐字读回；同一映像连续两轮均通过。实验证明修正有效，但尚未修改正式固件源码/链接脚本。
- 当前规避：生成可重复运行的固件时，将 `.sbss*`/`.scommon` 纳入清零范围；或者每轮重新装载一个正确初始化的完整映像。正式 Dhrystone 链接脚本尚未修复前，不用 HOLD/RESUME 做第二轮跑分。结果读取工具继续在读后保持 HOLD。
- 板卡收尾：重新装载原 606-word Dhrystone 镜像并逐字读回，复测得到 `0xA0290B08`、PASS、539,560,712 周期；读取后保持 HOLD。未重配置 FPGA，也未写 Flash。
- 诊断日志：`build/jtag_word_loader_cli_logs/hold-resume-diag-detail-load-20261129.log`、`hold-resume-start-check-load-20261129.log`、`hold-resume-sbss-fix-load-20261129.log`、`restore-original-dhrystone-20261129.log`。诊断 ELF、链接 map、辅助脚本均在忽略目录 `build/dhrystone_jtag_result/hold_resume_diag/`。

## 2026-11-29：RAM ACK 在无 CPU 请求时可能泄漏（已修正）

- 现象/风险：`servant_ram` 的 ACK 是寄存器信号，旧响应可能在下一周期 `cpu_cyc` 已撤销时仍为高。系统封装原来只根据 loader mode 屏蔽 ACK，可能把这个无请求的旧 ACK 透传给 SERV。
- 修正：`servant_jtag_ram_system.v` 的 CPU ACK 改为 `!i_loader_mode && cpu_cyc && ram_ack`。SERV 内部 load 数据寄存器仍由 `dbus_ack` 锁存，RF 写请求也包含总线 ACK；本问题是系统封装侧缺少请求有效限定，不是 `serv_bufreg2` 漏判 ACK。
- 验证：W=4 Verilator 集成测试增加 `cpu_cyc==0 && cpu_ack` 即失败的断言并通过；ACK 修正版 W=4 位流完成三轮板级 Dhrystone，自检均 PASS，均为 169,000,232 周期。因位流重建会改变布局布线，不能将既有加载稳定性问题完全归因于这一处修正。

## 2026-11-28：Dhrystone 映像全长 VERIFY CRC 不匹配

- 范围：Tang Nano 4K 单核 SERV JTAG RAM bridge，stage7 USER2 计时邮箱位流；映像 `build/dhrystone_jtag_result/dhrystone.bin`（2359 字节，补零至 16 KiB）。
- 现象：32 个 512 字节 WRITE 均收到 ACK，但一次性验证 16 KiB 返回 `STATUS_VERIFY_FAIL (0x84)`。相同位流下 blinky 和既有 `dhrystone_serv_fixed.bin` 全长验证通过；Dhrystone 新映像按 512 字节及 2 KiB 分段分别 VERIFY 时全部通过，说明当前证据指向全长校验路径/特定序列，而非可复现的 RAM 写丢失。
- 规避：`script/tangnano4k_serv_load.py` 将 VERIFY 按默认 2048 字节分成 8 段，每段都检查 FPGA CRC 状态和长度；所有分段通过后再发送 START。该镜像实测 8/8 通过，总加载、验证和启动时间 1.591712 秒。`script/tangnano4k_ram_crc_probe.py` 可用来定位更小的 CRC 不匹配区间。
- 未确认：RTL 中导致单次全长 VERIFY 不匹配的根因尚未定位；分段验证是已验证规避，不代表修复了硬件根因。
- 日志：`build/jtag_loader_logs/load-20261128-093827.log`、`build/jtag_loader_logs/load-20261128-093726.log`；分段探测输出来自实板命令行。

## 2026-11-28：阶段 3 JTAG RAM 桥接实板帧解析失败

- 范围：Tang Nano 4K `GW1NSR-LV4CQN48PC6/I5`，阶段 3 USER1 RAM bridge，Gowin Education V1.9.11.03；仅 FPGA 配置 SRAM，未写 Flash。
- 复现：运行 `script/program_tangnano4k_sram.ps1` 以 Programmer Operation 4 下载位流，再运行 `python script/tangnano4k_d2xx_jtag_ram_bridge_test.py`。USER2 初始签名 `0xB2` 正确；首个 528 字节帧后状态为 `BAD_FRAME (0x80)`，未得到 WRITE_OK/VERIFY_OK。
- 已确认：诊断构建回显 USER1 FIFO 收到 528 帧字节、结束边界到达，前三个头字节为 `4A 52 01`。Programmer 下载/读回 Verify success，之后 IDCODE `0x0100981B` 可读。故障在实板帧解析/同步 FIFO 读路径，尚未缩小到具体状态跃迁。
- 2026-11-28 解决：USER2 状态扫描的字节索引此前跨 IR 重选持续累加，且读状态时每字节单独 USB 往返。桥接器现于 USER2 上升沿重置索引，PC 侧在一个 MPSSE transaction 内读取 8 个字节；4/4 次初始状态读回稳定。
- 2026-11-28 解决：USER1 Capture/Shift 结束沿可能早于延迟 TCK 对最终 TDI 位的采样，立即写 marker 会令帧以缺少末尾 CRC 字节的状态结束。改为 `marker_pending`，下一延迟 TCK 周期再提交帧尾。随后 USER1 帧解析、完整 RAM CRC 校验和 START 在实板通过。
- 失败位流/日志仍保留用于溯源：诊断位流 `build/serv_gw_jtag_ram_stage5_diag3/tangnano4k/impl/pnr/project.fs`；原失败日志 `build/jtag_ram_bridge_logs/`。最终位流只写配置 SRAM，不写 Flash。
- 当前结果：stage5 final bitstream 加载后，16 KiB 影像三轮 CRC32=`9c8359a0`，全流程耗时 1.34 秒左右；4 字节 `--no-start` 验证也通过。实板确认 START ACK，不包含任意应用程序输出观测。位流存在未约束 TCK 警告，未做时序签核。
- 结论：该历史 BAD_FRAME/状态读回问题已修复；主机写入完成仍不能单独代表 FPGA 接收，必须以 USER2 ACK 与 RAM VERIFY 结果为准。
- 日志：`build/jtag_ram_bridge_logs/bridge-20261128-014749.log`、`bridge-20261128-015026.log`、`bridge-20261128-015157.log`、`bridge-20261128-015711.log`。

## 2026-11-28：阶段 2 Gowin 工程漏加入 debug mailbox 源文件

- 范围：单核 16 KiB SERV RAM 阶段 2，Gowin EDA Education V1.9.11.03。
- 现象：第一次隔离工程综合提示 `Instantiating unknown module 'servant_debug_mailbox'`。当前工作树的 `servant.v` 实例化了邮箱，但从已生成 FuseSoC 工程模板继承的 Tcl source list 没有该新增模块。
- 修复：`script/build_tangnano4k_jtag_ram_stage2.ps1` 显式将 `servant_debug_mailbox.v` 加入 Tcl 文件列表，并从仓库复制当前 SoC/邮箱 RTL 到隔离副本。全新输出目录重建后 Gowin 综合、P&R 和位流生成通过。
- 限制：失败只发生在初始构建脚本文件清单，不是 RTL 行为失败；旧失败目录保留在未跟踪的 `build/` 下，验证候选为 `build/serv_gw_jtag_ram_stage2_verified/`。

## 2026-11-28：Tang Nano 4K USER1 大块扫描命令边界

- 范围：单核 SERV JTAG RAM 装载阶段 1，板载 BL702/FTDI 兼容 MPSSE 与 Gowin `GW_JTAG`。
- 现象：将 16 KiB 数据封装为一条 MPSSE `0x19` 命令发送后，调试器返回 `FA 66`，后续 MPSSE/Programmer 操作需要重新枚举 USB 才恢复。
- 结论与规避：Sipeed 当前公开 BL702 源码定义 JTAG RX 缓冲区 4 KiB、USB 包 64 字节；本板实测支持分批连续扫描。使用每批 1024 字节、命令总长低于 4 KiB 的 MPSSE `0x1B` bit-out 数据批次，保持 USER1 Shift-DR 连续，并在末尾显式更新 DR。16 KiB 实测后续 4/4 通过。
- 现象：MPSSE `0x39` 是字节输出/输入命令；漏掉 `length` 后的 TDI 字节会造成命令流错位，不能把“主机写入成功”当作 FPGA 接收成功。
- 状态回读规避：通过 USER2 以 8 个独立的 8-bit 扫描回读 64-bit `{signature,version,count,CRC}` 状态，每次捕获推进字节索引；固定值探针和动态 CRC 均实板验证通过。
- 日志：阶段 1 测试输出位于 `build/jtag_block_benchmark_logs/`；仅 SRAM 下载，无 Flash 写入。

## 2026-11-25：FuseSoC 的 Verilator 启动器路径

- 范围：FPGASERV v0.0.9，`corescore_2x8k` 默认 lint target；FuseSoC 2.4.7、Verilator 5.055 devel、Windows。
- 现象：`fusesoc run --build` 调用 `verilator` 时，安装目录下的启动器无法由当前 Windows 进程启动；直接调用 `verilator_bin.exe` 又默认寻找不存在的 `/yosyshq/share/verilator/include`，FuseSoC/Edalize 的错误处理还遇到 stderr 编码异常。
- 规避：在当前 PowerShell 进程设置 `VERILATOR_ROOT` 为 `C:\Users\maco\AppData\Local\oss-cad-suite\share\verilator`，直接用 `C:\Users\maco\AppData\Local\oss-cad-suite\bin\verilator_bin.exe --lint-only -f <生成的.vc> -Wall -Wno-fatal`；该配置 lint 通过。
- 限制：这只是本地命令规避，没有修改系统 PATH 或安装文件；标准 FuseSoC build 流程仍待修复/验证。

## 2026-11-25：Tang Nano 4K SERV PLL primitive / VCO 配置

- 范围：FPGASERV v0.0.9，器件 `GW1NSR-LV4CQN48PC6/I5`，Gowin EDA Education V1.9.11.03。
- 尝试 1：顶层实例化 `rPLL`，综合报 `EX0312: There is no rPLL resource in current device`。该 GW1NSR-4C 构建应使用器件支持的 `PLLVR` primitive。
- 尝试 2：切换 `PLLVR`，配置 27 MHz 输入、54 MHz 输出、ODIV=8，综合报 `EX0311: Invalid VCO frequency`，工具给出的可接受范围为 600–1200 MHz。
- 解决：配置 `IDIV_SEL=0`、`FBDIV_SEL=1`、`ODIV_SEL=16`，输出仍为 54 MHz，VCO 提高到 864 MHz。综合、布局布线、STA 和位流生成成功。
- 最终 STA：54.000 MHz 生成时钟，Fmax 61.925 MHz，最差 setup slack +2.370 ns，setup/hold 违例均为 0。
- 限制：未下载至板卡，尚未实测 54 MHz 启动和长期稳定性。

## 2026-11-25：CoreScore 双核中未使用的核心被综合器删除

- 范围：`corescore_2x8k` 双核 Tang Nano 4K Gowin target，Gowin EDA Education V1.9.11.03。
- 现象：第一版 core 1 的 GPIO 输出没有进入顶层输出逻辑；即使给 `q1` 加 `syn_keep`，综合仍删去 core 1，报告只有 5 块 BSRAM。
- 处理：让 core 1 单独运行一段 GPIO 固件，将其 GPIO 高电平作为 LED 使能，并将 LED 输出组合为 `~(q0 & q1)`；core 0 继续运行已验证的闪灯镜像。
- 验证：P&R 报告现为 10/10 BSRAM（8 SP、2 SDPB），两个独立 8 KiB RAM 均保留；54 MHz 约束下 Fmax 61.845 MHz、最差 slack +2.349 ns、setup/hold 违例为 0。
- 板级验证：Gowin Programmer CLI 通过 USB Debugger A 通道 0、2.5 MHz 完成 SRAM Program and Verify，返回 `Verify success`；用户确认 LED 正常闪烁。只写配置 SRAM，未写 Flash。

## 2026-11-25：双 SERV 不同闪烁周期实验

- 配置：CoreScore package `0.1.1`；core 0 固件 `DELAY=0x40000`，core 1 固件 `DELAY=0x80000`。顶层 LED 由 `~(q0 & q1)` 形成，因此是两个软件 GPIO 高电平的重叠，不是独立显示两个 LED。
- 验证：Gowin 综合、布局布线和 54 MHz STA 通过；资源 586 Logic（516 LUT、70 ALU）、407 FF、10/10 BSRAM；Fmax 61.845 MHz，slack +2.349 ns，setup/hold 违例端点为 0。SRAM Program and Verify 返回 `Verify success`，未写 Flash。
- 板级验证：用户确认 LED 规律闪烁，且比 core0/core1 使能版本慢；SRAM 下载读回通过，未写 Flash。

## 2026-11-25：共享程序 RAM 仲裁应答延迟导致重复字节事务

- 范围：`corescore_2x8k` 共享程序 RAM 双 SERV 仿真，CoreScore package `0.1.2`。
- 现象：首条 `mhartid` 指令可读，但连续取指时下一条指令的最低字节被上一条指令末字节替代；CPU 随后执行错误指令，GPIO 探针失败。
- 原因：RAM 的 `ack` 经共享仲裁器再寄存一拍；主设备看到 `ack` 并撤销 `stb` 前，字节 RAM 会把仍有效的请求当作新事务重启，破坏四字节节拍对齐。
- 修复：事务完成后字节 RAM 等待请求撤销再重新接收；共享仲裁器在返回应答后暂停选通该 RAM，直到获准主设备撤销 `stb`。
- 验证：`mhartid_probe_tb` 通过（两核相同固件读取 0/1）；`shared_memory_fabric_tb` 通过（争用应答与私有 RAM 隔离）。Gowin P&R 也通过；还未下载板卡。

## 2026-11-25：双核 LED 频率辨识固件

- 配置：双核共享程序 RAM 版本 v0.0.15；core0 计数延时 `0x40000`，core1 计数延时 `0x200000`，即 core1 的翻转周期为 core0 的 8 倍。
- LED 输出仍为 `~(q0 & q1)`；预期 core1 的 GPIO 高电平期间可看到 core0 的较快闪烁，core1 拉低期间 LED 熄灭。
- 验证状态：固件构建及 Gowin P&R 已通过；未下载板卡，LED 实际模式仍待确认。

## 2026-11-26：Programmer CLI 频率参数格式

- 范围：v0.0.16 双核 C 闪灯位流，Gowin Programmer CLI V1.9.11.03 Education，USB Debugger A/FT2CH 通道 0。
- 现象：操作 4 已识别 GW1NSR-4C，但以 `--frequency 2.5` 调用时返回 `1164@jtagmode: run_ns--float divmod()`，没有得到 Verify 成功。
- 处理：按本机既有命令格式改为 `--frequency 2.5MHz`，使用 `Gowin USB Cable(FT2CH)`、通道 0 重试。
- 结果：SRAM Program and Verify 返回 `Verify success`，退出码 0；只写易失 SRAM，未写 Flash。首次通用错误不能作为成功记录。
- 固化：后续使用 `script/program_tangnano4k_sram.ps1`，只传数值 `-FrequencyMHz 2.5`；脚本追加 `MHz`、拒绝错误格式，并检查 `Verify success`，避免重复手工拼写。

## 2026-11-26：双核 SP32 Gowin wrapper 生成与重复构建

- 范围：CoreScore 双核 2 KiB 合并数据 RAM，Gowin EDA Education V1.9.11.03。
- 现象一：首次综合报 `Module 'servant_ram_sp32_gowin' does not have a parameter named memfile_upper`。fabric 对行为 RAM 与生成的 SP wrapper 使用同一组参数，但生成器当时漏声明了这个兼容参数。
- 修复：SP wrapper 也声明 `memfile_upper`（原语映像在生成时已将两份 1 KiB 数据合并为 `INIT_RAM`，参数不参与硬件行为）。重新综合、P&R 和位流生成通过。
- 现象二：重跑构建脚本时，之前运行已把工作树中的 Gowin Tcl 源路径替换为生成的 SP32 源；脚本只接受原始行为模型路径，因而退出。
- 修复：构建脚本现在兼容“行为模型路径待替换”或“生成原语路径已存在”两种状态，并在缺少两者时从 RAM 文件列表插入生成源。第二次完整构建通过。
- 限制：错误发生在本机生成目录的中间产物，不涉及仓库源 RTL；当前构建生成的位流尚未下载到板卡。
# 2026-11-29：RV32IC W=1 跑分前 USER1 RAM 读回错误（根因待查）

- 范围：Tang Nano 4K，SERV `WIDTH=1`、压缩指令与对齐器开启、CSR-off、系统时钟 54 MHz；Dhrystone 2.1 固件 20,000 次，xPack GCC 15.2.0-1，`-O3 -march=rv32ic_zicsr -mabi=ilp32`。
- 验证：Verilator 5.055 系统集成仿真通过，覆盖 SERV 启动/HOLD、RAM 随机读写、边界错误、USER2、abort、RESUME。Gowin Education V1.9.11.03 综合/P&R 通过，资源 781 LUT、43 ALU、459 FF、9/10 BSRAM；位流 `SecurityBit: OFF`。Programmer Operation 4 写配置 SRAM 并读回验证成功，没有写 Flash。
- 现象：JTAG RAM CLI 在写完 440 words 后进行读回，首字读到 `0x03000000`，预期 `0x00004137`；USER2 `WRITE=0x30`、`READBACK` 后 `0x10`，未报 overflow、地址或 Wishbone 错误。额外诊断在地址 `0x3FF0` 写入 `0xA55AC33C`，随后仍读到 `0x03000000`。该值与前一个 `READ` 控制 token 的 opcode 字节相同，提示 USER1 TDO 可能返回了移位寄存器旧内容，但目前只是现象推断，尚未用逻辑分析或更小 RTL 探针确认。
- 处置：没有恢复 SERV，也没有把未校验固件作为有效跑分启动。板上 CPU 处于 HOLD；本轮没有 Dhrystone 周期数或 DMIPS/MHz 结果。压缩指令功能本身未被证明失败；综合和仿真结果也不能代替板级取指验证。
- 文件与日志：位流 `build/serv_gw_jtag_word_loader_rvc_w1_20261129/tangnano4k/impl/pnr/project.fs`；编译镜像 `build/dhrystone_rvc_width1_20261129/dhrystone.bin`；SRAM 下载日志 `build/programmer_logs/tangnano4k-sram-20261129-224430.log`；USER1 首次加载日志 `build/jtag_word_loader_cli_logs/dhrystone-rvc-w1-20261129.log`。这些均在忽略的 `build/` 目录。
- 下一步：先在 USER1 PHY/TAP 信号上定位为何 USER2 状态可读而 USER1 RAM TDO 数据没有更新，再做板级复验；不要把重复扫描或绕过读回校验当作根因修复。
- 27 MHz 对照（同日）：PLL 使用 `IDIV_SEL=1`、`FBDIV_SEL=1`、`ODIV_SEL=32`，得到 `sys_clk=27.000 MHz`、VCO=864 MHz；P&R Actual Fmax 为 48.454 MHz。Dhrystone 计时启动门限同步改为 40,500,000 周期，配置 SRAM Program and Verify 成功且未写 Flash。USER1 CLI 仍在首字失败（读 `0x01004137`，期望 `0x00004137`）；只读检查在 2 MHz 与 1 MHz MPSSE TCK 下均读出错误内容，且个别字变化。USER2 未报错误，SERV 保持 HOLD，固件未运行，没有有效分数。位流、固件和日志在 `build/serv_gw_jtag_word_loader_rvc_w1_27mhz_20261129/`、`build/dhrystone_rvc_width1_27mhz_20261129/`、`build/programmer_logs/tangnano4k-sram-20261129-230343.log`、`build/jtag_word_loader_cli_logs/dhrystone-rvc-w1-27mhz-20261129.log`。
- 2026-11-29 READ 状态及 continuation 专项检查：脚本 `script/check_tangnano4k_read_mode.py` 发送 `SET_ADDR(0)`、`READ` 后立即切 USER2，读到 `0x50`（HOLD=1、READ_MODE=1），证明 READ 的 Update-DR/命令分发已生效。随后切回 USER1 发送 continuation，TDO 返回 `0x01004037`；`READ_DATA_END` 扫描返回 `0x02077111`。固件文件前两字为 `0x00004137`、`0x02977111`，两字均不匹配。发 END 后 USER2 回到 `0x10`。因此“READ 没进入读状态”已排除；剩余范围是写入 RAM 的数据、Wishbone 实际读值或 TDO 位采样/移位解码，当前结果尚不能区分它们。日志：`build/jtag_word_loader_cli_logs/read-mode-check-20261129-234924.log`。未重配 FPGA、未写 Flash，SERV 最终保持 HOLD。
- 2026-11-30 GW_JTAG TCK 延迟级数板测：增加可配置参数 `JTAG_TCK_DELAY_STAGES` / `-JtagTckDelayStages`，其余配置保持 W=1、RVC、CSR-off。4、6、10、12 级位流均 P&R 和 SRAM Program/Verify 成功，但发 HOLD 后 USER2 仍为 `0x00`，命令未被状态确认；8 级原位流可确认 HOLD=`0x10`、READ=`0x50`。恢复 8 级后对初始化 RAM 读两字，TDO 返回 `0x03000000`、`0x00000000`，而位流初始化镜像前两字为 `0x40000537`、`0x00050513`，仍不匹配。结论：控制路径对 TCK 延迟级数敏感，8 级让控制命令可用；单改延迟级数未修复 USER1 数据回读。各构建资源为 4/6/8/10/12 级分别 777/779/781/783/785 LUT、43 ALU、459 FF、9/10 BSRAM。位流位于对应 `build/serv_gw_jtag_word_loader_rvc_w1_tckdelay*_20261129|20261130/tangnano4k/impl/pnr/project.fs`；板测日志为 `read-mode-check-tckdelay6-20261129.log`、`read-mode-check-tckdelay10-20261130.log`、`read-mode-check-tckdelay8-restored2-20261130.log`。所有配置操作只写 SRAM，未写 Flash；最终恢复 8 级并保持 SERV HOLD。


## 2026-11-30：GW_JTAG 用户逻辑切换系统时钟同步采样（板级尚不稳定）

- 设计假设：PLL 系统时钟 54 MHz，BL702/MPSSE TCK 设为 2.5 MHz，频率比 21.6:1。扫描移位、USER1/USER2 状态和 Wishbone 控制都由 `i_sys_clk` 驱动；外部 TCK/TDI/Capture/Update/USER 选择信号经双触发器同步，TCK 上升沿只作系统时钟使能。需要保证 TCK 每个半周期内有足够系统时钟采样。
- 实现：新增 `servant/jtag_user1_word_loader_sync_ip.v`。Capture/Update qualifier 可能在 TAP 状态转换后作为状态电平出现，因此独立检测 qualifier 同步沿，TCK 上升只推进移位。
- 仿真：Verilator 5.055 devel，系统时钟 55.56 MHz、异步 TCK 2.5 MHz；`script/test_jtag_user1_word_loader_sync.ps1` 通过，覆盖 HOLD、WRITE mode、地址设置、连续读和 READ_DATA_END。仿真台模拟 TAP 状态转换后 qualifier 才变化，但没有 Gowin GW_JTAG 硬核模型。
- 综合：Gowin Education V1.9.11.03 P&R/位流通过；资源 765 LUT、43 ALU、447 FF、9/10 BSRAM。P&R 仍报告 TA1132：`tck_pad_i` 被视为时钟但未创建时钟，不能视作 TCK 时序签核。诊断位流 SHA-256 `1D18A3237D85834AD4962993EC9B8CD583F096CA469F060875C07EF3E5F5C676`，路径 `build/serv_gw_jtag_word_loader_rvc_w1_tcksync_eventfix_explicit_end_20261130/tangnano4k/impl/pnr/project.fs`。
- 板测 A：SRAM Program and Verify 成功。USER2 初值 `0x00`，HOLD 后 `0x10`，READ 后 `0x50`；continuation 与 READ_DATA_END 扫描读回 RAM 初始化字 `0x40000537`、`0x00050513`。但此轮 WRITE mode 未置位，READ_DATA_END 后 READ_MODE 未清（仍为 `0x50`）。日志 `build/jtag_word_loader_cli_logs/read-mode-check-tcksync-eventfix-20261130.log`。
- 板测 B：新建位流重新写入 SRAM 后，探测初始 USER2=`0x00`，HOLD 后仍为 `0x00`，脚本停止后续操作。日志 `build/jtag_word_loader_cli_logs/read-mode-check-tcksync-end-split-fresh-20261130.log`。同一同步设计的板级命令结果不稳定，仿真通过及单次数据匹配不足以宣称同步采样可靠。
- 边界与下一步：所有操作仅写 FPGA 配置 SRAM，未写 Flash。最后一次 HOLD 未确认，因此当前 SERV 是否处于 HOLD 未确认。下一步应从 USER2 增加更新事件诊断，或建立更贴近 GW_JTAG 的 TAP 时序模型，先查清 Capture/Update 和扫描边界，再做连续命令复测；现阶段保留原 8 级延迟路径。
## 2026-11-30 同步采样失败定位补充

- 板上诊断位流 `...tcksync_trace...` 的 USER2 trace 显示：HOLD 后 USER1 Update toggle 从 0 翻转为 1，证明 Update-DR 事件确实被同步逻辑检测到；但 mailbox token 变为控制位 0、opcode `0x08`，而主机发送的是控制位 1、opcode `0x04`。该组合与整帧左移一位相符，说明问题已越过“Update 是否到达”，落在 token 位采样/扫描相位。
- 仿真 trace 增加每次扫描的 TCK 移位计数与 TDI 重组值。按旧的 `capture_seen_on_tck` 边界门控，某些 33-bit scan 计数为 33，另一些为 34；对 SET_ADDR 的扫描，TDI 重组结果偶发等于上一条 READ token。读回也出现 word0 变成 `0x12345678` 或右移一位的情况。此行为与用两个独立同步器分别同步 TCK 和合并 Capture/Shift qualifier、再组合判定同一扫描边界存在相位竞争相符；但测试台不是 Gowin GW_JTAG 硬核模型，不能单独作为板级根因定论。
- 尝试“扫描开始后固定数 33 个边沿”以及“延后一个系统时钟再读 TDI”均未通过 `script/test_jtag_user1_word_loader_sync.ps1`：前者仍错读 RAM/帧，后者连 WRITE token 都错误。实验代码已撤回到此前版本，未将失败改法留作正式实现。
- 本轮没有重新下载位流，也没有写 FPGA SRAM/Flash；硬件仍是此前诊断位流状态。板上当前 HOLD 状态未重新确认。
- 当前结论：Update-DR 检测不是主要故障点；独立同步后 TCK、TDI 与 Capture/Shift 边界的对应关系仍未建立正确模型。不可声称“只需等一拍”或“固定 33 次”已解决。下一步应拿到 Gowin GW_JTAG 对 TDI、DRCK、Capture/Shift qualifier 的边沿关系，构造覆盖每个系统时钟相位的 primitive 模型，并逐 scan 断言实际 33-bit TDI token 与 Update 捕获值一致后再上板。
- 可复现仿真失败记录：`build/jtag_user1_word_loader_sync_trace_edgefix_20261130/test.log`（RAM continuation 错位）；`build/jtag_user1_word_loader_sync_trace_shiftcount_20261130/test.log`（scan 计数 33/34、SET_ADDR token 被 READ 替代）；`build/jtag_user1_word_loader_sync_phasefix_20261130/test.log`（WRITE token 错误）。均为 Verilator 5.055 devel，测试台 TCK 2.5 MHz、sys_clk 55.56 MHz。

### Gowin 原语时序资料复核（2026-11-30）

- Gowin UG290 的 JTAG 图只定义 TAP 流程：Capture-DR 后进入 Shift-DR，在 Shift-DR 移入/移出位，随后 Exit1-DR、Update-DR；文档没有说明 GW_JTAG `tck_o`、`tdi_o` 与合并 `shift_dr_capture_dr_o` 的原语级先后关系。GW1NSR DS861 指定 JTAG TDO 从 TCK 下降沿后有效（最大 10 ns），但这仍不是 GW_JTAG 用户输出的建模说明。
- 参考 LiteX `GowinJTAG` 实现，其源码注释明确 `GW_JTAG` 的 TDI 输出由 TCK 注册，Capture/Shift 是合并指示；它用历史值在专用 `jtag` 时钟域重建 Capture 与 Shift，并对 TCK 加 8 级 LUT 延迟。其 JTAG PHY 与系统域之间使用异步 FIFO。此代码是开源实现经验，不是 Gowin 官方保证或本项目的实板验证。
- 结合本项目的 33/34 次扫描计数，当前较强的失败机制是：系统域各自同步 TCK、TDI、Capture/Shift 后，按相对到达拍组合判定扫描边界；系统时钟比 TCK 快只能保证有多个采样机会，不能保证这些独立同步路径保留原来的同拍/先后关系。Update toggle 被检测但 token 位错，符合此类边界/采样相位错误。
- 后续优先验证“GW_JTAG 前端留在 TCK 域（primitive 的 TCK 需按 Gowin/LiteX 经验延迟对齐），仅 33-bit token 用单 token CDC 跨到 sys_clk”架构；先基于 primitive 边沿模型做相位扫描和 token 精确比对，再决定板测。该方向尚未实现。
- 资料：Gowin [UG290 Programming and Configuration User Guide](https://cdn.gowinsemi.com.cn/UG290-2.5.3_Gowin_FPGA%E4%BA%A7%E5%93%81%E7%BC%96%E7%A8%8B%E9%85%8D%E7%BD%AE%E6%89%8B%E5%86%8C.pdf)、[GW1NSR DS861](https://www.gowinsemi.com/upload/database_doc/47/document/5c36e77302539.pdf)、LiteX [`GowinJTAG` and `JTAGPHY`](https://raw.githubusercontent.com/enjoy-digital/litex/master/litex/soc/cores/jtag.py)。

## 2026-11-30 TDI 原语一级流水假设复测

- 用户指出的时序模型：第一个 TCK 上升沿由 GW_JTAG 将外部 TDI 锁入 primitive 内部寄存器，用户可见 `tdi_o` 对本次边沿采入的数据要到随后才稳定；用户逻辑应在后续沿消费前一沿采到的 TDI。这个模型与 LiteX 源码“GW_JTAG TDI 由 TCK 注册”的注释一致，但仍缺 Gowin primitive 官方时序图确认。
- 复测改动：在同步版中暂存一个 TDI bit，下一次移位时消费前一沿的数据，并在 Update-DR 把最后一位合入 token；扫描输出仍按 33 个移位沿推进。Verilator 5.055 的全流程测试仍失败：前三条 HOLD/WRITE/HOLD 可通过，但 SET_ADDR (`0x101000000`) 的 mailbox 仍读成上一命令样式 `0x103000000`，地址提前到 `0x04`，continuation 读到第二个测试字 `0x12345678`，期望第一个字 `0xA55AC33C`。日志 `build/jtag_user1_word_loader_sync_tdipending_trace_20261130/test.log`。
- 另外再延后一拍系统时钟采样的版本更早失败：WRITE (`0x102000000`) 变成 `0x004000000`，即控制帧整体左移，日志 `build/jtag_user1_word_loader_sync_tdipending_settle_20261130/test.log`。因此“额外等一个 sys_clk”不是等价于“在第二个 TCK 消费前一沿的 TDI”。
- 两个试验性 RTL 改动均已撤回；未写板上 SRAM/Flash。结论仍未闭环：用户指出的 primitive TDI 时序值得作为主假设继续验证，但当前测试台还不能忠实刻画 GW_JTAG 输出延迟与 33 位帧边界，不能据失败判定这个时序假设错误。下一步先做最小原语时序模型，显式记录每个 pad TDI、`tdi_o` 更新、同步采样、移位和 Update 的边沿对应，验证首位、末位及 token，再改正式 RTL。

## 2026-11-30 Capture 后第二个 TCK 前沿采样试验

- 按用户明确的时序要求，在 Capture/Shift qualifier 已同步有效后跳过第一个检测到的 TCK 上升沿，从第二个边缘开始用 TCK 前沿前采到的 `tdi_pre_tck` 移位；板级顶层 `JTAG_TCK_SYNC` 与 JTAG wrapper `USE_SYSCLK_TCK` 默认均改为 1，选择 GW_JTAG TCK 直连，不经过 LUT 延迟链。
- 同步 qualifier 低电平时无条件清除 `capture_seen_on_tck`，不再依赖低电平期间恰好出现 TCK 上升沿。
- Verilator 仿真仍失败：HOLD/WRITE/SET_ADDR/READ 控制 token 均完整重组，但扫描移位计数仍交替出现 33/34；RAM word 0 回读 `0x52ad619e`，与初始化值 `0xA55AC33C` 相差右移一位。日志：`build/jtag_user1_word_loader_sync_capture_low_rearm_20261130/test.log`。
- 因此该边界重置没有消除相位/帧边界问题；同步版和无 LUT 延迟路径尚未通过验证。本轮没有下载位流或写入板上 SRAM/Flash。

## 2026-11-30 Capture/Shift qualifier 相位矩阵与三级同步试验

- 试验目标：检查 33/34 次移位是否由 GW_JTAG 合并的 `shift_dr_capture_dr_o` 与同步 TCK 相对到达系统域的时序造成。Gowin 本机 `GW_JTAG` 是黑盒；以下均为行为假定仿真，不等于硬核实测。
- 测试台可控制 qualifier 相对 Capture TCK 边沿的延时，并选择它在最后移位边沿后立即撤销，或延至离开 Shift 后撤销；每条扫描断言必须恰好移入 33 位且 Update mailbox 与发送 token 一致。
- 两级 `capture_sync` 阶段扫描：qualifier 在 Capture 边沿后 0–12 ns 生效时失败，出现 33/34 位混合和读回右移；延后 13–35 ns 时 23/23 个偏移模型完整通过。qualifier 在边沿前生效会固定多移一位；若在最后移位边沿后立即撤销，则末位可能未被系统域接收。
- RTL 假设试验：将 Capture/Shift qualifier 同步链加至三级，TCK 检测仍为两级；模型限定为 qualifier 在 Capture TCK 边沿后生效，并在最后数据移位边沿后撤销。Verilator 对 0–35 ns 的 36 个起始相位偏移全部通过：每帧严格 33 次移位、token mailbox 精确相等、RAM word 0/1 回读 `0xA55AC33C` / `0x12345678`。
- 负向模型：qualifier 在 Capture 边沿前提前生效，以及保持到 Shift 退出后的额外 TCK 边沿，均被严格 33 位断言拒绝（观察到 34 次移位）。这说明边界电平的时刻决定结果；前者/后者不是已确认的 GW_JTAG 实际行为。
- 可复现脚本：`script/test_jtag_user1_word_loader_sync_matrix.ps1`。Verilator 5.055 devel，自动运行 36 个通过模型及 2 个负向模型；结果表和逐例日志在 `build/jtag_user1_word_loader_sync_matrix_final_20261130/`，汇总为 `summary.csv`。
- 限制：测试台直接驱动 GW_JTAG 输出信号，没有 Gowin primitive 仿真模型。未综合、未下载位流、未写板上 SRAM/Flash；三级同步只是候选假设，必须先通过实际 primitive/TCK 相位验证，不能据此声称板级问题已修复。

- 候选 RTL 构建复核（Gowin Education V1.9.11.03，`GW1NSR-LV4CQN48PC6/I5`，CSR=0、SERV W=4、压缩指令=0、`JtagTckSync=1`）：综合、P&R、位流生成均通过。资源 676 Logic（620 LUT、56 ALU）、461 FF、9/10 BSRAM。位流 SHA-256 `8CB3D09D31D281D049443E298B801F491596491B0139EC80994385D2A5A2AE0F`，位流保存在忽略目录 `build/serv_gw_jtag_word_loader_capture_sync3_matrix_20261130/tangnano4k/impl/pnr/project.fs`。
- Gowin P&R 仍报 TA1132：`tck_pad_i` 被识别为时钟但未创建时钟约束。构建确认同步版和 TCK 直连分支可实现，不代表时序签核。没有下载位流，没有写 SRAM/Flash。

## 2026-11-30 三级 qualifier 候选位流板测

- 候选位流：`build/serv_gw_jtag_word_loader_capture_sync3_matrix_20261130/tangnano4k/impl/pnr/project.fs`，SHA-256 `8CB3D09D31D281D049443E298B801F491596491B0139EC80994385D2A5A2AE0F`。使用 Gowin Programmer Operation 4 写配置 SRAM 并 Verify 成功；没有写 Flash。User Code=`0x0000D1A6`。
- 随后的 RAM loader 在发送 RAM 数据前发送 HOLD，并读 USER2=`0x00`，与预期 HOLD 位 `0x10` 不符，于是立即停止。记录：`build/jtag_word_loader_cli_logs/board-program-20261130-075803.log`、`board-load-20261130-075803.log`。
- 只读复查 Programmer Operation 0：IDCODE=`0x0100981B`、User Code=`0x0000D1A6`、Status=`0x0003B020`，确认器件仍在线且当前 SRAM 配置仍是候选位流。只读 USER2 查询连续 5 次均为 `0x00`，日志 `build/jtag_word_loader_cli_logs/user2-readonly-candidate-20261130.log`。未再发 USER1 token，未改动 RAM，也未重新配置。
- 结论：本次同步版候选不能确认 USER1 HOLD 命令生效，故板级验收失败；但现有观测不能区分命令扫描边界/TDI 采样错误与 USER2 状态读取路径问题。三阶段 qualifier 仿真通过只覆盖测试台假设，不能作为 GW_JTAG 硬件时序正确的证据。后续应先增加可观测的扫描计数/token trace 或用最小原语测试位流确认 Capture、Shift、Update 和 USER2，再申请新的 SRAM 配置尝试。

## 2026-11-30 两级同步板上移位计数

- 按要求将 `capture_sync` 改为两级，与 TCK/TDI/Update/USER 选择同步链一致；新增 `JTAG_SCAN_COUNT_TRACE`，USER2 低 8 位回传扫描计数。计数器统计系统域中 qualifier 有效期间检测到的 TCK 上升沿（跳过该帧的首个边界沿），不是外部逻辑分析仪直接测得的 pad 边沿。
- Gowin Education V1.9.11.03，GW1NSR-LV4CQN48PC6/I5，CSR=0、SERV W=4、COMPRESS=0、`JTAG_TCK_SYNC=1`、`JTAG_SCAN_COUNT_TRACE=1`；综合/P&R/位流生成通过，679 Logic（612 LUT、67 ALU）、460 FF、9/10 BSRAM。仍有 TA1132 `tck_pad_i` 未约束警告。位流 SHA-256 `B62783A94F5569D56729D1A4C0117BD09F3F9E927E7F2BC25C2ECD819F845284`。
- Programmer Operation 4 写配置 SRAM 并 Verify 成功，User Code=`0x000061D2`；未写 Flash。PC 连续发全零 USER1 33-bit 无操作 token，并切到 USER2 读回计数 10 次：`32×8、33×1、64×1`。首次 6-bit 试版的读数另有 `32、33、63`。板测日志：`build/jtag_shift_count_logs/sram-program-20261130-085630.log`、`read-count-20261130-085630.log`；早期 6-bit 读数记录在当轮终端输出，重复测试日志在 `build/jtag_shift_count_logs/read-count-20261130-085421-*.log`。
- 结论：两级同步版本仍不能稳定地把一次 USER1 扫描计为 33；出现 32、33、64 表明系统域对 qualifier/TCK 边界的计数有漂移或额外边沿。USER2 计数回读已实板打通，但它只报告内部事件计数，不能单独断言物理扫描边沿的确切数量。尚未复测 HOLD、RAM 读写或 TDO RAM 数据。
- 可复现：构建 `.\script\build_tangnano4k_jtag_word_loader.ps1 -SourceWorkDir 'build\serv_gw_jtag_word_loader_capture_sync3_matrix_20261130\tangnano4k' -OutputDir 'build\serv_gw_jtag_shift_count_2ff_8bit_20261130\tangnano4k' -JtagTckSync 1 -JtagScanCountTrace 1 -WithCSR 0 -ServWidth 4 -ServCompress 0`；板测 `.\script\test_tangnano4k_jtag_shift_count.ps1 -Bitstream 'build\serv_gw_jtag_shift_count_2ff_8bit_20261130\tangnano4k\impl\pnr\project.fs' -Channel 0`。板测脚本只写配置 SRAM，随后 10 次 USER2 计数读取，不写 Flash 或 SERV RAM。

## 2026-11-30：同步版 Update/TDI/Capture 边沿修正（仿真通过，尚未上板）

- Update 提交条件由同步后的 `Update-DR` 上升改为 `USER1 && Update-DR && TCK下降沿`，使 token 不会在 Update 状态刚出现时于 TCK 周期中间提前提交。
- 逐信号复核后，TDI 改为使用两级同步后的当前值；TCK 上升沿检测后延迟一个系统时钟再消费，使两级同步后的 TDI/qualifier 有额外稳定时间。Capture/Shift qualifier 在 TCK 低相位保存，在对应上升沿处理；只有检测到低 qualifier 的 TCK 边沿才重新武装，避免 qualifier 在最后一个 Shift 沿后撤销时漏掉该沿。
- 定向和默认 Verilator 行为模型各通过 7 帧 USER1 扫描：每帧计数 33，发送 token、移位寄存器与 mailbox 相同；HOLD、WRITE、SET_ADDR、READ、continuation、READ_DATA_END 均通过，RAM word0/1 为 `A55AC33C` / `12345678`。bench 还断言 `token_valid` 只能由前一系统周期的 `update_commit` 触发。
- 日志：`build/jtag_user1_word_loader_sync_update_edge_phase17_v4/test.log`、`build/jtag_user1_word_loader_sync_update_edge_default_v4/test.log`。这两个模型直接驱动 GW_JTAG 用户侧信号，不包含 Gowin 原语模型；仿真通过不证明原语相位或实板行为。没有下载位流或操作板卡 SRAM/Flash。

## 2026-11-30：同步边沿候选位流实板测试

- 构建参数：Gowin Education V1.9.11.03，`GW1NSR-LV4CQN48PC6/I5`，CSR=0、SERV W=4、COMPRESS=0、`JTAG_TCK_SYNC=1`、`JTAG_DEBUG_TRACE=1`。综合/P&R/位流生成通过，682 Logic（615 LUT、67 ALU）、461 FF、9/10 BSRAM；仍有 TA1132 `tck_pad_i` 未约束警告，未做 TCK 时序签核。
- 位流：`build/serv_gw_jtag_word_loader_tcksync_edgefix_20261130/tangnano4k/impl/pnr/project.fs`，SHA-256 `34069F2A14CDFC7143C36EF69C8095C3478908BA2151F3B34158D36DD8A7F891`。
- Programmer Operation 4 SRAM Program and Verify 成功，User Code=`0x000013D8`；随后 Operation 0 读到 IDCODE=`0x0100981B`、相同 User Code。没有写 Flash。
- `script/test_tangnano4k_jtag_sync_edgefix.ps1` 随后发出 HOLD 并检查 USER2；脚本在数据写入前停止。33-bit trace 报 USER2=`0x20`、mailbox opcode=`0x08`、control=`0`；PC 发送的 token 是 HOLD opcode=`0x04`、control=`1`。独立 8-bit USER2 读取三次稳定为 `0x20`。因此此候选的端到端读回检查失败。
- 解读限制：33-bit USER2 的 status 与 mailbox 字段都表现出可能的一位回读偏移；`0x20` 也可能是 `HOLD + UPDATE_TOGGLE` 的 `0x90` 左移后的低 8 位。尚不能据此断定 token 没被正确提交或 SERV 进入 WRITE_MODE。未发 RAM 数据，片内 RAM 未改；SERV HOLD 状态未确认。当前配置 SRAM 留在本候选位流。
- 日志：`build/jtag_sync_edgefix_logs/sram-program-20261130-094732.log`、`read-mode-20261130-094732.log`、`user2-8bit-status-20261130.log`、`idcode-postcheck-20261130.log`。后续应先隔离 TDO 的 Capture/Shift 采样相位与 USER2 位序，再决定是否修改 token 输入路径；不可用同步行为模型通过替代实板结论。

## 2026-11-30 同步边沿候选计数版实板复测

- **测试目标**：对改过的同步边沿 JTAG 逻辑连续执行 10 次 33-bit USER1 空操作扫描；每次之后切到 USER2 读取 FPGA 内部计数。通过条件明确为 10/10 个样本都等于 33。测试只写 FPGA 配置 SRAM；不写 Flash，不向 SERV RAM 写数据。
- **位流与配置**：Gowin Education V1.9.11.03，GW1NSR-LV4CQN48PC6/I5，`JTAG_TCK_SYNC=1`、`JTAG_TCK_DELAY_STAGES=0`、`JTAG_SCAN_COUNT_TRACE=1`、CSR=0、SERV W=4、COMPRESS=0。综合/P&R/位流生成成功；SHA-256 `EC65E3D12B21B943B9E6B2B27A114DB4BE99F096F6EEB8D4122E03F0ED8E8082`。SRAM Program and Verify 成功，User Code=`0x0000FA9F`。
- **实测**：10 次 USER2 解码值全部为 `0x40`（十进制 64），直方图 `64:10`；因此既定 10/10=33 验收**失败**。日志：`build/jtag_shift_count_logs/sram-program-20261130-100500.log`、`build/jtag_shift_count_logs/read-count-20261130-100500.log`。
- **解读边界**：USER2 诊断字段取自 FPGA 的 8-bit `scan_shift_count`。这个计数器统计系统时钟域检测到的 TCK 上升事件，并在该扫描边界重新开始计数。此前 USER2 回读曾出现 32、33、64，且回读链路存在一位对齐疑点；所以本次只能确认主机重复读到 `0x40`，不能排除 USER2/TDO 解码偏一位，也不能把 64 直接认定为真实物理移位数。稳定的错误读数不满足“计数正常”。
- **脚本修正**：`script/read_tangnano4k_jtag_shift_count.py` 现在只有所有样本均为 33 才返回 PASS，否则返回 FAIL；旧版本仅判断“读到数据”而错误打印 PASS。该修正没有再次触碰板卡。

## 2026-11-30 Update 提交改为等待下一 TCK 上升沿

- 根据系统域用户逻辑比 GW_JTAG 输出晚一拍的时序，Update-DR 被同步逻辑观察到后先置 `update_pending`；只有之后检测到的同步 TCK 上升沿才提交 `scan_shift_user1` 到 `token_mailbox`。已删除原来在同步 TCK 下降沿直接提交的条件。
- 仿真台增加断言：`update_commit` 必须与 `tck_rise` 同周期；token_valid 必须由前一周期提交产生。Verilator 端到端仿真通过，恰好 33 位/帧、token 与 mailbox 相同，HOLD、WRITE、SET_ADDR、READ continuation 和 READ_DATA_END 的 RAM 读回通过。
- 命令：`script/test_jtag_user1_word_loader_sync.ps1 -OutputDir build\jtag_user1_word_loader_sync_update_rising_20261130 -CaptureDelayNs 1 -CaptureBefore 0 -DeassertMode 0`；日志 `build/jtag_user1_word_loader_sync_update_rising_20261130/test.log`。
- 限制：该仿真直接驱动 GW_JTAG 用户侧信号，不含 Gowin primitive 模型；本次没有综合、下载或写 SRAM/Flash。当前源码中的 USER2 仍走同步版系统时钟逻辑，尚未恢复原 TCK 异步 Capture/Shift/状态同步路径；计数诊断也仍覆盖 USER2 状态字。这是待处理项。

## 2026-11-30 Update 上升沿与 USER2 异步回读复测

- USER1 Update：系统域观察到 `USER1 && Update-DR` 后置 `update_pending`，只有下一次同步 TCK 上升沿才提交 token。USER2：Capture/Shift 寄存器及 status 两级同步器由 `i_jtag_tck` 驱动，恢复原 TCK 域回读；`SCAN_COUNT_TRACE=1` 时计数放 `[15:8]`，原 status byte 仍在 `[7:0]`。
- Verilator 5.055 行为模型仿真通过：Update 只能在 `tck_rise` 提交；USER2 返回 HOLD 状态位；USER1 每帧计数 33、mailbox 与所发 token 相同；HOLD/WRITE/SET_ADDR/READ continuation/READ_DATA_END 与 RAM 双字读回通过。模型直接驱动 GW_JTAG 用户侧信号，不包含 Gowin 原语模型。日志 `build/jtag_user1_word_loader_sync_user2_async_20261130/test.log`。
- Gowin Education V1.9.11.03 对 GW1NSR-LV4CQN48PC6/I5 综合、P&R、位流生成通过；参数 CSR=0、SERV W=4、COMPRESS=0、`JTAG_TCK_SYNC=1`、`JTAG_TCK_DELAY_STAGES=0`、`JTAG_SCAN_COUNT_TRACE=1`。位流 `build/serv_gw_jtag_word_loader_update_rise_user2_async_20261130/tangnano4k/impl/pnr/project.fs`，SHA-256 `DD0BE4F7B615803D98C6EA2DC4C1BFA4D8D0075BB10307E10390F880822DFBB7`。TA1132 `tck_pad_i` 未创建时钟约束仍存在。
- 单板复测只通过 Programmer Operation 4 写配置 SRAM 并 Verify，User Code=`0x00008235`；没有写 Flash 或 SERV RAM。PC 先发 HOLD，再做 10 次 USER1 空操作并读取 33-bit USER2 诊断字。10/10 都解码为 USER2 状态 `0x20`、计数 `64`；期望 HOLD 状态位 `0x10` 和计数 `33`，严格验收失败。日志 `build/jtag_shift_count_logs/sram-program-20261130-102942.log`、`build/jtag_shift_count_logs/read-count-20261130-102942.log`。
- 状态与计数同时呈现左移一位的迹象：若 TDO 样本整体偏一位，`0x10` 可被解码成 `0x20`，计数附近的值也可能偏移。但当前数据不能证明 USER2 的真实捕获值，也不能断言 Update 是否已被系统逻辑执行或 FPGA 实际移位数；不将这次板测记为通过。当前 SRAM 保持此诊断位流，SERV 是否处于 HOLD 未确认。
- 板测调用：`script/test_tangnano4k_jtag_shift_count.ps1 -Bitstream build\serv_gw_jtag_word_loader_update_rise_user2_async_20261130\tangnano4k\impl\pnr\project.fs -Channel 0`。测试脚本仅写配置 SRAM，发送 HOLD，不写 SERV RAM/Flash。

## 2026-11-30 Update 下降沿与 USER2 异步回读再次复测

- Update 时序按最新判断改为：系统域首次观察到 `USER1 && Update-DR` 后置 pending，在下一个同步 TCK 下降沿提交；新增 `update_seen`，Update qualifier 持续为高时只接受一次。此前的上升沿提交版本已被此实现取代。
- USER2 仍用 TCK 域 `posedge i_jtag_tck` 捕获/移位，状态通过两级寄存器同步到 TCK 域。诊断计数在 `[15:8]`，原状态字在 `[7:0]`。
- Verilator 5.055 行为模型通过：Update 提交只发生于 TCK 下降沿、每条命令只提交一次；逐帧移位计数 33、mailbox 与 token 相同，USER2 HOLD 状态和 RAM continuation 读回通过。日志 `build/jtag_user1_word_loader_sync_user2_async_falling_20261130/test.log`。该模型不是 GW_JTAG primitive 模型。
- Gowin Education V1.9.11.03，GW1NSR-LV4CQN48PC6/I5，综合/P&R/位流生成通过；CSR=0、SERV W=4、COMPRESS=0、`JTAG_TCK_SYNC=1`、TCK delay=0、scan count trace=1。位流 `build/serv_gw_jtag_word_loader_update_fall_user2_async_20261130/tangnano4k/impl/pnr/project.fs`，SHA-256 `DA85CD441F40359B26CDB2C40E128EEAA9B64836AE98A15B3C556E9A451BBACC`；仍有 TA1132 `tck_pad_i` 未创建时钟约束。
- 实板重测只写配置 SRAM，Program and Verify 成功，User Code=`0x0000E6B2`；未写 Flash 或 SERV RAM。测试先发送 HOLD，再运行 10 次 33-bit 空操作 USER1 扫描，并以 33-bit USER2 扫描读状态/计数。HOLD 后和 10 轮样本全部解码为状态 `0x20`、计数 `64`，严格目标 HOLD=`0x10`、计数=`33` 未通过。日志 `build/jtag_shift_count_logs/sram-program-20261130-104919.log`、`build/jtag_shift_count_logs/read-count-20261130-104919.log`。
- 与此前上升沿版本的 `0x20/64` 一致，因此仅把提交从上升沿改为下降沿没有改变实板回读结果。左移一位仍只是解释假设，不能确认 TDO 的实际采样对齐、Update 是否被接受或 SERV 是否 HOLD。最后配置 SRAM 留在本位流；未继续发 token 或写内存。

## 2026-11-30：USER1 TCK 前沿直接采样候选

- 移除 sys_clk 扫描路径的 `scan_tdi_pending` 和 qualifier 同步采样；USER1 TDI、Capture/Shift、Update 在 `posedge i_jtag_tck` 处理。Capture/Shift 拉低的前沿继续采入 TDI 并关闭扫描，覆盖末位。
- 为保留现有系统接口，TCK 域仅用 toggle 事件通知 sys_clk 域；系统侧 `token_mailbox`、单周期 `token_valid` 及 RAM/Wishbone 接口不变。此候选未下载到板。
- Verilator 5.055 定向命令：`script/test_jtag_user1_word_loader_sync.ps1 -OutputDir build/jtag_user1_word_loader_sync_tck_edge_20261130 -CaptureDelayNs 1 -CaptureBefore 0 -DeassertMode 1`。通过 33 位计数、token/mailbox 一致、USER2 count=33 与 RAM continuation 两字读回。DeassertMode 0 也通过；mode 2 将 qualifier 延迟到 Exit1 之后，超出所采用的时序模型，作为负向模型出现 34 位并失败。
- Gowin Education V1.9.11.03 综合/P&R/位流生成通过；CSR=0、SERV W=4、COMPRESS=0、`JTAG_TCK_SYNC=1`、TCK delay=0、debug/count trace=1。资源 701 Logic（626 LUT、75 ALU）、499 FF、9/10 BSRAM。位流 SHA-256 `E8714A1BFA5167E9F55C4C08DC7846C45E55C1FBE2B4E7CF665A226AC156B7AE`。TA1132 `tck_pad_i` 未建时钟约束。
- 测试台用 `tap_tdi <= tdi` 模拟注册 TDI，不含 Gowin `GW_JTAG` 原语。结果只证明 RTL 行为仿真和综合/P&R；原语输出相位与实板行为尚未验证。旧 system-level regression 使用另一套 `jtag_user1_word_loader_core.v`，不作为本候选验证证据。

## 2026-11-30：TCK 前沿采样候选 SRAM 板测

- 目标：Tang Nano 4K / GW1NSR-4C，Gowin Programmer CLI Operation 4，USB Debugger A / FT2CH channel 0，2.5 MHz。位流 `build/serv_gw_jtag_user1_tck_edge_20261130/tangnano4k/impl/pnr/project.fs`，SHA-256 `E8714A1BFA5167E9F55C4C08DC7846C45E55C1FBE2B4E7CF665A226AC156B7AE`。
- SRAM Program and Verify 成功，User Code=`0x0000A13D`；随后 Programmer Operation 0 只读得到 IDCODE=`0x0100981B`、相同 User Code，器件仍在线。未写 Flash。
- D2XX 诊断初始 USER2=`0x00`；发送 HOLD 后仍为 `0x00`，trace 控制位=`0`、opcode=`0x00`、high24=`0x000041`。脚本在 HOLD 未确认时停止，没有发送 READ、没有写 SERV RAM。SERV 是否处于 HOLD 未确认。
- 结果：该候选的实板 USER1 HOLD 检查失败；不能据此直接归因于 TCK 前沿 RTL，因为 USER2/TDO 回读也可能未对齐。当前 SRAM 仍运行此候选；没有进行第二次配置或重试。日志：`build/jtag_sync_edgefix_logs/sram-program-20261130-132615.log`、`build/jtag_sync_edgefix_logs/read-mode-20261130-132615.log`。

## 2026-11-30：TCK 前沿采样候选计数读回

- 未重新下载位流。使用 `script/read_tangnano4k_jtag_shift_count.py --channel 0 --repeat 10` 在当前 SRAM 候选上读取 USER2 计数；脚本仅发送 HOLD 和 10 个全零 USER1 token，再用 USER2 读取状态/计数，不写 Flash 或 SERV RAM。
- 结果：HOLD 后状态=`0x00`、计数=64；10 轮状态均为 `0x00`，计数直方图为 `64:5, 65:5`，严格期望 HOLD 和 33 位均未满足。日志 `build/jtag_shift_count_logs/read-count-tck-edge-20261130.log`。
- 这是 USER2 解码出的内部计数，不是逻辑分析仪测量的 pad TCK 数。由于状态字同样为 `0x00`，尚不能排除 USER2/TDO 回读对齐问题；SERV HOLD 未确认，未做 RAM 写入或其他测试。
## 2026-11-30：USER1 下降沿方案首次实板验证未通过

- 系统域检测 TCK 下降事件的候选通过 Verilator 仿真：33 位 token、USER2 计数 33、HOLD 和 RAM 双字回读均通过；日志 `build/falling_edge_tester_sim2/test.log`。Gowin 综合/P&R/位流生成通过，位流 `build/falling_edge_tester_build/tangnano4k/impl/pnr/project.fs`，SHA-256 `5FAA7C4B804BA35B40B7E14E682CB111CD5623A1A941A49233C1362988AD6380`。仍有 TA1132 TCK 时钟约束警告。
- Programmer Operation 4 只写配置 SRAM 并 Verify 成功，User Code `0x0000B5FA`；日志 `build/jtag_sync_edgefix_logs/sram-program-20261130-204033.log`。没有写 Flash。
- PC 发 HOLD 后，USER2 状态仍为 `0x00`，trace 未显示预期 opcode；诊断在 READ/RAM 访问前停止。日志 `build/jtag_sync_edgefix_logs/read-mode-20261130-204033.log`。未写 SERV RAM。
- 同一 SRAM 位流上追加一次只读诊断，USER2 译出的扫描计数为 62、状态 `0x00`，期望计数 33 和 HOLD 状态位。日志 `build/jtag_shift_count_logs/read-count-20261130-204050-351600.log`。既有 USER2 回读存在位偏移疑点，因此 62 不能直接认定为真实移位次数；但本次板级验收明确失败。下一步需区分 GW_JTAG 合并 Capture/Shift 首次有效下降事件的真实相位与 USER2/TDO 译码偏移，不重复无变化下载。
- 2026-11-30 重复性检查：不重新配置 FPGA，使用 `python script/read_tangnano4k_jtag_shift_count.py --channel 0 --repeat 20`，每轮关闭并重新打开 D2XX，共运行 3 轮。每轮 HOLD 后计数均为 62，随后 20 次空 USER1 扫描的 USER2 译出计数也全部为 62（合计 60/60）；状态始终为 `0x00`，脚本按预期返回 FAIL。日志 `build/jtag_shift_count_logs/read-count-20261130-212616-384820.log`、`read-count-20261130-212622-958294.log`、`read-count-20261130-212624-403666.log`。这证明译出值在当前连接与位流上稳定；若 USER2 确有整体左移一位，内部原始计数会是 31，但该位序尚未独立校准，不能把“31 次”视为实测结论。测试没有写配置 SRAM、Flash 或 SERV RAM。
- 2026-11-30 主机起始状态复核：`encode_scan(HOLD_SERV)` 生成起始 `4B 02 01`，按 MPSSE 长度 N−1、TMS LSB-first 解码为 3 个 TMS 时钟 `1,0,0`，从 Run-Test/Idle 依次到 Select-DR、Capture-DR、Shift-DR；随后四条 `1B 07` 各送 8 位，`6B 00 81` 送第 33 位并使 TMS=1，结尾 `4B 01 01` 的 TMS 序列 `1,0` 经 Update-DR 回到 Idle。脚本发出的 TAP 状态顺序与方案的 T2 Capture、T3 Shift 假定相同；这只是主机命令流静态核对，不证明 GW_JTAG 用户侧 `tck_o` 与合并 qualifier 的实际输出相位，也不校准 USER2 TDO 位序。

## 2026-11-30：USER1 起点、TDO 及 USER2 首位定位与实板修复
### GW_JTAG Capture 装载与 TDO 下降沿截止时序经验

- USER1 在 GW_JTAG 的首次 Capture/Shift 有效事件到来时，必须立即把待回读数据装入扫描寄存器；把该事件只记作 Capture、等下一事件再装载/开始处理，会使首位 D0 丢失。实板变长扫描中，33 位帧曾因此仅被内部计入 31 位，随后 Update 被拒绝。
- 首位 TDO 必须在相应 TCK 下降沿前稳定，因为板上 GW_JTAG 接口在该下降沿取得用户 TDO；仅保证信号在下一上升沿前有效是不够的。错过该下降沿会造成逐字回读整体错位一位。
- 当前 USER1 用系统时钟域的 Capture/Shift 同步结果预装共用 33 位扫描寄存器；随后同步检测 TCK 上升事件右移，下降事件写入 TDI bit32。USER2 采用独立的 TCK 域路径，在首次 Capture/Shift 有效时通过组合旁路提供 TDO bit0，再于下一 TCK 上升沿推进移位寄存器。两条实现路径不同，但都满足“首次有效 Capture 立即准备首位，下降沿前 TDO 就绪”。
- 证据：早期首位错位的实板回读 `0x80000A6E`、`0x000A0A26` 分别是初始化字 `0x40000537`、`0x00050513` 左移一位；修复后 33 位计数、初始化字回读、RAM 写后读回及 16 KiB CLI 逐字校验均通过。最终复用版记录见 `doc/project_status.md`。
- 适用范围：这是 Tang Nano 4K 上 GW_JTAG 用户接口的实测时序经验。系统时钟过采样路径有同步器延迟，首位应预装并提前满足 TDO 截止；不要把通用 TAP 状态图的 Capture/Shift 状态边界直接等同于用户逻辑采到数据的时刻。

- 变长扫描（旧下降沿位流，未重配）：`script/probe_tangnano4k_scan_length.py` 对 31、32、33 位各测 5 次，USER2 译出计数分别固定为 58、60、62；34、35 位在 66/67 间交替。日志 `build/jtag_shift_count_logs/scan-length-20261130-213651-791368.log`。按“USER2 整体左移一位”解释，33 位帧内部只接收 31 位。34 位前置 0 + 33 位 HOLD 后状态从 `0x00` 变 `0x20`；34 位 RESUME/HOLD 又使状态 `0x20→0x00→0x20`，证明控制字错位而非主机少发送位。日志 `scan-length-20261130-213814-538690.log`、`scan-length-20261130-213948-396123.log`。34 位仅用于定位，不作为最终协议。
- USER1 起点改为第一个可见的合并 Capture/Shift 下降事件进入 Shift；正常 33 位 RESUME/HOLD 实板使 USER2 原始状态 `0x20→0x00→0x20`。但首版回读两字 `0x80000A6E`、`0x000A0A26`，恰为初始化字 `0x40000537`、`0x00050513` 左移一位。用 0x3B 分段读和 0x39 整字节读返回相同字节，排除这两种 MPSSE 收包方式差异。日志 `build/jtag_shift_count_logs/readback-alignment-20261130-214749-134531.log`、`readback-alignment-20261130-215023-540729.log`。
- USER1 输入和回读改成独立 33 位移位寄存器：TDI 在同步 TCK 下降事件移入；TDO 在合并信号有效后提前装载、同步 TCK 上升事件后推进。带 TDO pad 下降沿锁存的 Verilator 5.055 仿真通过，日志 `build/jtag_user1_word_loader_dual_shift_20261130/test.log`。27 MHz 实板只读初始化两字与期望完全相同；位流 SHA-256 `158DB34AF020F96DC5C1939C833F4416126B286074B4F3BB3FC7C3827BF03223`，Programmer SRAM Verify 日志 `build/programmer_logs/tangnano4k-sram-20261130-215407.log`，读回日志 `build/jtag_shift_count_logs/readback-alignment-20261130-215411-106107.log`。
- USER2 保持 TCK 域移位，在合并信号首次有效时组合送出首位，并在下一 TCK 上升沿把寄存器预推进一位。串行 TDO 仿真通过，日志 `build/jtag_user1_word_loader_user2_serial_20261130/test.log`。最终 27 MHz 位流 SHA-256 `9DFBBE0E7C3B6FE3A2DC94FC5C45AAB1AD9BF060C07E21EE3270504ACF1F37B0`，Gowin Education V1.9.11.03 对 GW1NSR-LV4CQN48PC6/I5 综合/P&R 成功，资源 686 LUT、67 ALU、530 FF、9/10 BSRAM。Programmer Operation 4 仅写配置 SRAM 并 Verify 成功，日志 `build/programmer_logs/tangnano4k-sram-20261130-215925.log`。
- 最终实板：`script/read_tangnano4k_jtag_shift_count.py --channel 0 --repeat 10` 返回 PASS，计数 10/10 为 33，HOLD 位始终有效；状态字 `0x10/0x90` 的 bit7 是 Update trace 翻转。`script/check_tangnano4k_read_mode.py` 返回 PASS，READ/END 进入并退出，初始化 RAM 前两字 `0x40000537`、`0x00050513` 正确。`script/probe_tangnano4k_word_write_read.py` 在 SERV HOLD 下写片内 RAM `0x3FF0=0xA55AC33C`、`0x3FF4=0x12345678`，逐字回读一致，错误状态位为 0，结束仍 HOLD。日志依次为 `build/jtag_shift_count_logs/read-count-20261130-215929-125046.log`、`build/jtag_word_loader_cli_logs/read-mode-check-20261130-215934.log`、`write-read-probe-20261130-220050-540476.log`。未写 Flash。
- 时序限制：最终构建目录 `build/serv_gw_jtag_word_loader_user2_aligned_27mhz_20261130/tangnano4k/` 的系统时钟约束为 27 MHz，报告 Actual Fmax 44.454 MHz；STA 仍报 2 个 setup 和 82 个 hold 违例，最差 setup -5.227 ns 属于 TCK→系统时钟同步器跨域路径。TCK 端口还有 TA1132 未建时钟警告；不能称为完整时序签核。此前 54 MHz 首事件候选 Actual Fmax 49.713 MHz，故正式实板复测改用 27 MHz。最终位流板测通过只能证明当前板卡/频率下这些功能，尚未证明 54 MHz 或全 16 KiB、5 秒目标。
- 完整 CLI 板测补充：由当前构建的 `blinky.hex` 前 11 个 32 位字按 little-endian 生成 44 字节 `.bin`，`script/tangnano4k_jtag_word_loader.py` 对 11 个 word 完成写入、逐字读回和 RESUME，用时 0.617 秒，日志 `build/jtag_word_loader_cli_logs/load-20261130-220321.log`。再将同一 44 字节后补零到 16384 字节，CLI 对 4096 个 word 逐字回读全部匹配，`TOTAL_SECONDS=1.524`，达到 5 秒目标；HOLD/WRITE/READBACK/RESUME 状态无错误，最终 CPU 已恢复运行。日志 `build/jtag_word_loader_cli_logs/load-20261130-220408.log`，输入在忽略的 `build/jtag_word_loader_cli_logs/blinky_16k_from_verified_hex.bin`。这项补充完成了当前 27 MHz 位流的 16 KiB 功能和时间验收，但不消除上条所列 TCK 跨域 STA 警告，也不等同于 54 MHz 验证。未重新配置 FPGA、未写 Flash。

## 2026-12-01：USER1 同步路径缓存移除后 Verilator 扫描 token 对齐未通过

- `script/test_jtag_user1_word_loader_sync.ps1` 在 USER2 宽度 8 和 33 的运行中，先报 Update-DR 后 `last_sample_pending` 未清零；增加 Update 收尾处理后，继续报期望 token `0x104000000`、接收 token `0x102000000`。扫描 token 与 Capture/Shift 边界相差一位的问题未定位，因此该测试不能作为读回优化通过的证据。
- 同一最终 RTL 下，RAM controller 12/16 位定向测试和通用 USER1 TDO CDC/连续读回/END 测试通过；Gowin 27 MHz P&R/位流生成通过。层级 RAM controller FF 53→21。由于同步系统端到端仿真未通过，本次未将该位流上板。
- 最终候选位流位于 `build/read_cache_final27/tangnano4k/impl/pnr/project.fs`，SHA-256 `71DF4C7BB5B6692CA143628972CEAAC00155FC72440E7AE25458A105933549DA`。本记录只确认仿真现象，不推断真实板级协议必然存在相同偏移。

## 2026-12-01：USER1 同步路径缓存移除后扫描 token 对齐未通过（已定位并修复）

- 初始复现：USER2 宽度 8 和 33 的同步测试报期望 token `0x104000000`、接收 token `0x102000000`。逐 TCK/系统时钟事件追踪发现 Shift 收尾/Exit1-DR 到 Update-DR 边界上升事件到达时，`scan_phase` 仍为 `SCAN_SHIFT`，而 `capture_shift_sync_sys=0`、`update_sync_sys=1`；旧移位条件仍推进扫描寄存器。随后新增的 Update-DR pending 收尾把该帧提交，错误变成可见 token。优化前标签也有同一未门控条件，故不能归咎于 RAM 缓存移除；优化前标签自带 bench 的同一收尾时序复现为另一种失败：`last_sample_pending=1`、扫描寄存器 `0x002000000`、mailbox 为 0，帧未提交；pending 收尾修复后才显现为 `0x102000000`。这解释了仿真旧版为何没显示该错误 token，但旧实板运行是否经历相同 qualifier 时序仍未验证。Capture/Shift 有效期间的首个上升沿是正常 TDO 推进，不应跳过。
- 修复：仅当 `scan_phase==SCAN_SHIFT && capture_shift_sync_sys && !update_sync_sys` 时推进 USER1 扫描寄存器；另保留 Update-DR 最终 TDI 收尾处理。USER2 宽度 8/33 重新运行均通过，token `0x104000000` 原样接收。
- RAM 读回缓存移除也揭示地址时序问题：SERV RAM 输出在 CYC 空闲时仍随地址自由运行，ACK 时立即递增会让下一次 Capture 看到下一个 word。按用户要求不增加输出保持；读 ACK 只置 pending，下一次被接受的 Capture 先采旧地址输出、同拍启动地址递增。同步连续读回断言通过。
- 最终重新构建的 27 MHz 位流位于 `build/capture_increment_final27/tangnano4k/impl/pnr/project.fs`，SHA-256 `C9DF0D3B3ABCEC66B1261066F330A0B3597A7BE01F7C9349CC2AC736F012B20F`；P&R 通过，整机 358 FF/741 LUT/9 BSRAM。最终位流尚未上板，不能将仿真和 P&R 当作板级验证。

## 2026-12-01：USER1 最后一位 qualifier 提前撤销反例与修正

- 原门控要求 `capture_shift_sync_sys=1` 才推进扫描寄存器。`deassert_mode=1` 在最后有效 TCK 上升沿后 1 ns 撤销 qualifier，USER2 8/33 均把 HOLD token `0x104000000` 收成 `0x108000000`，说明最后必要右移被漏掉。主机脚本中第 33 位通过 `0x6B` 在 TMS=1 的最后移位时钟发出；Update 在其后，没有早发。
- 修订为 `tck_rise_sys && scan_phase==SCAN_SHIFT && user1_sync_sys && !update_sync_sys`。USER2 8/33 的 `deassert_mode=0` 与 `1` 完整同步仿真均通过，token 和连续读回正确。`deassert_mode=2` 把 qualifier 保持到 Exit1→Update 上升沿后 1 ns；8/33 的 token 显示正确但 HOLD 未执行。缺少 GW_JTAG 实际 qualifier 延时波形，暂列未解决的接口时序边界，不能仅凭 bench 注释判定真实硬件是否应支持。
- Gowin 默认 27 MHz P&R 成功：整机 358 FF、711 LUT、38 ALU、9/10 BSRAM；jtag_loader 层级 100 FF、133 LUT。位流 `build/last_bit_gate_final27/tangnano4k/impl/pnr/project.fs`，SHA-256 `29EBB7EAE7C48A27BCF2E6E71D0D381357FEED105073956B0604894FD6774D43`。该位流随后完成实板 SRAM Program/Verify、8 word 冒烟、16 KiB/4096 word 逐字读回，均通过；日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-125406.log`。未写 Flash。

## 2026-12-01：最后下降事件未完成末位是本地状态滞留的根因

- 最后有效 TCK 下降事件时，仿真记录为 `scan_phase=SCAN_SHIFT`、`capture_shift_sync_sys=0`、旧 `last_sample_pending=0`。旧 RTL 同拍置 pending，却只按旧 pending 值决定是否接收末位，故漏掉这次下降事件，下一次上升事件仍处于本地 SHIFT。Update 不是测试脚本提前发出的；主机第 33 位在 TMS=1 的移位时钟发出后才进入 Exit1→Update。
- 已撤销此前 `!update_sync_sys` 与 Capture/Shift qualifier 两种移位门控实验。当前 TCK 上升移位条件恢复原式，最终 TDI 在第一个 qualifier 已撤销的下降事件写入，状态转 `SCAN_COMPLETE`；Update 只提交完成帧。
- USER2 8/33 的 qualifier 默认及提前撤销仿真均 PASS。延迟撤销至 Exit1→Update 之后的 `deassert_mode=2` 失败，`0x104000000→0x082000000`，真实 GW_JTAG 信号时序是否覆盖该情形尚未确认。
- 最终 27 MHz 位流 `build/final_fall_complete27/tangnano4k/impl/pnr/project.fs` SHA-256 `C998741B76DA8F6C9B51C674FB84C46973FE8B2BB06657C0673F81EEE373232B`，P&R 358 FF/727 LUT/9 BSRAM；实板 SRAM 校验、8 word 冒烟、16 KiB/4096 word 读回均通过。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-130238.log`，未写 Flash。

## 2026-12-01：删除冗余的 USER1 末位 pending 标志

- 当前 `SCAN_SHIFT` 在第一个 qualifier 已撤销的 TCK 下降事件直接接收最终位并进入 `SCAN_COMPLETE`，因此 `last_sample_pending` 重复表达同一条件；已删除该寄存器及其 testbench 引用。用户指出置 pending 时不应依赖 `!update_sync_sys`；此置位逻辑已随标志一起删除，TCK 上升移位条件不含 Update 或 qualifier 门控。
- USER2 8/33 × qualifier 默认/提前撤销四组同步仿真 PASS。延迟撤销 `deassert_mode=2` 失败，真实 GW_JTAG 输出是否覆盖这种时序尚待测量。
- 27 MHz P&R：loader 99 FF/129 LUT，整机 357 FF/749 LUT/9 BSRAM；相对保留标志的上一构建减少 1 FF。位流 SHA-256 `DB79E0D1BA0B227DE5C0900C25E0C9F043D77F4EEDC6F3726BB1EA37A660912A`。实板 SRAM Verify、8 word 冒烟、16 KiB/4096 word 逐字读回通过；日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-135215.log`，未写 Flash。
- 2026-12-01 用户对 mode 2 的接口约束更正：该模式人为把 Capture/Shift qualifier 保持到 Exit1-DR→Update-DR 上升沿之后，真实 GW_JTAG 不会产生这一时序。此前将 mode 2 视为待支持硬件边界、并为其尝试 Update/qualifier 移位门控，是错误的测试目标；门控已撤销。mode 2 仅保留为故障注入，不计入功能验收。
