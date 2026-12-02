# 验证环境

更新日期：2026-12-01

## 本机已核验工具

| 工具 | 版本/位置 | 核验范围 |
|---|---|---|
| Git | `C:\Program Files\Git\cmd\git.exe` | 初始化 CompIP 本地仓库 |
| FuseSoC | 2.4.7，`%APPDATA%\Python\Python312\Scripts\fusesoc.exe` | SERV core setup |
| Verilator | 5.055 devel，oss-cad-suite | 解压器、SERV 集成、同步 USER1 JTAG 仿真 |
| C++ 编译器 | oss-cad-suite 随附 MinGW g++ 16.2.0 | Verilator 仿真模型编译 |
| xPack RISC-V GCC | 15.2.0-1，`%APPDATA%\xPacks\riscv-none-elf-gcc\xpack-riscv-none-elf-gcc-15.2.0-1\bin` | Dhrystone 2.1 RV32I/Zicsr 固件编译 |
| Gowin | V1.9.11.03 Education，`C:\Gowin\Gowin_V1.9.11.03_Education_x64` | Tang Nano 4K 综合、布局布线、SRAM 位流生成 |

以上 Verilator 和 Gowin 工具已用于本轮仿真、器件构建及 Tang Nano 4K 实板验证。本轮没有安装或修改系统配置；实板测试的写入范围和结果见下文。

## FuseSoC core setup

从仓库根目录运行：

```powershell
$fusesoc = "$env:APPDATA\Python\Python312\Scripts\fusesoc.exe"
& $fusesoc --config .\fusesoc.conf --cores-root .\3part\GoWinJtagLoader run --setup --target=tangnano4k servant
```

2026-12-01 在 `3part/GoWinJtagLoader` 副本中，以同一隔离配置和本地 cores root 执行 setup，退出码为 0，成功展开 `serv`、`servile`、`servant` 三个 core。FuseSoC 提示 `RISCV_FORMAL` 和 `SERV_CLEAR_RAM` 参数类型 `vlogdefine` 对当前 setup backend 不受支持；setup 阶段未因此失败。

第一次使用机器全局 FuseSoC 配置时，它会扫描并混入 `D:\2026work\FPGASERV` 下多个同名 core。为避免重复 core 覆盖，项目命令使用根目录 `fusesoc.conf` 并显式指定第三方快照为 cores root。

本步骤仅验证 core 文件展开，不等同于 RTL 仿真、综合、布局布线、板级验证或压缩 IP 集成验证。

## 单核 SERV 压缩启动集成验证

本节记录历史自动启动版本、已实板验证的软件启动基线，以及第二阶段资源优化版本。软件启动基线已完成 Verilator、SERV 系统仿真、Gowin 综合/P&R 和 Tang Nano 4K SRAM 板测；第二阶段版本已完成单元/系统仿真和综合/P&R，尚未板测；各版本结果分别列出。

FuseSoC core 为 `stonechs:compip:servant_compressed:0.1.0`，target `tangnano4k_compressed`。当前已按 stage-0/目标/源/临时栈布局重新构建，综合和 P&R 通过。

先前基线集成次序：JTAG loader 在 HOLD 期间将 32-bit RAM words 写入源区；检测 HOLD 下降沿后，解压器独占 RAM，从源区逐字节解析压缩流，在目标区写入 32-bit 指令并从目标区读取最近历史；只在 HEADER 状态识别 `8'hFF` 结束，然后解除 SERV reset。当前目标次序改为 JTAG 分段写 stage-0/压缩流、RESUME 执行 stage-0、软件经 MMIO 启动解压；实现细节见 `Docs/16指令差分字节流解码方案.md`。

当前软件启动仿真（2026-12-01）：

```powershell
.\script\test_delta16_ram_decompressor.ps1
.\script\test_dhrystone_servant_compressed.ps1
```

两条命令均通过。第一条验证 seed、历史差分、全位图旁路和 `FF` 结束符。第二条使用 xPack GCC 15.2.0-1 重新构建 stage-0 和 Dhrystone 镜像，再由当前 SERV 系统 testbench 经 loader Wishbone 模拟装入 stage-0/压缩流并释放 CPU；stage-0 实际执行 MMIO 配置及 START，解压完成后检查目标区 `0x400` 起 606 个 Dhrystone 指令 word，逐项与原始 `.text` 一致。此仿真没有执行完整 Dhrystone 自检，也没有包含物理 USER1 TAP。Verilator RTL elaboration 有 `UNOPTPUBLIC` 提示；解压器单测有一个 unsigned 常量比较提示。C++ 编译有 WinLibs/Verilator 头文件属性及宏重定义提示，均未阻止仿真通过。

当前系统仿真已暴露此前集成源码的一个 elaboration 错误：`with_compdec` 是 `servant_mux` 参数，不能作为端口连接。已改为在实例参数列表传递；修正后软件启动系统仿真通过。

以下验证命令及结果为 2026-12-01 自动启动基线历史记录：

```powershell
.\script\test_delta16_ram_decompressor.ps1
.\script\test_servant_compressed_system.ps1
.\3part\GoWinJtagLoader\script\test_jtag_user1_word_loader_sync.ps1
.\script\build_servant_compressed.ps1
```

自动启动版本的历史 Verilator 结果：差分 seed/替换/结束符；JTAG loader 总线装入后检测 RESUME 并完成 SERV 启动；同步 USER1 TCK 采样、HOLD 和 RAM continuation 读回；实际编译的 Dhrystone RV32I `.text` 通过 loader 总线装入后完整解压，606 个目标 word 逐项一致。系统 testbench 模拟 loader Wishbone 总线；USER1 TAP 同步逻辑由单独的同步 JTAG testbench 覆盖，尚无将物理 JTAG TAP 和解压系统放进同一个 testbench 的端到端测试。

旧自动启动版本对器件 `GW1NSR-LV4CQN48PC6/I5` 的 P&R 资源为 867 LUT、144 ALU、592 FF、682 CLS、9/10 BSRAM（8 SP + 1 SDPB）、7 I/O；其位流 SHA-256 为 `06BE6789E9B6080063328AE5E8B552CD71A21D3ADD8A33F1B34AFD168673BE9E`。此数据仅作旧基线参考。

旧自动启动版本的 2026-12-01 Tang Nano 4K 板测通过：Gowin Programmer 在 USB Debugger 通道 0、2.5 MHz 下对 `GW1NSR-4C` 执行 SRAM Program and Verify，返回 `Verify success`。随后 USER1 将 Dhrystone Delta16 镜像（1,760 bytes，440 words）写入 SERV RAM `0x2000..0x26DF`，读回逐 word 一致并发出 RESUME。SERV 解压并运行 Dhrystone 2.1 的 20,000 次循环；经 USER1 暂停后从 mailbox `0x3FFC` 读到 `0xA0290B08`，最高位通过标志为 1，低 31 位 cycle 计数为 539,560,712；读取后已恢复 SERV。此次只配置 FPGA SRAM 并写入 SERV RAM，没有写 Flash。该基线日志位于忽略目录 `build/tangnano4k_dhrystone_program.log`、`build/tangnano4k_dhrystone_load.log`。

2026-12-01 软件启动方案 Tang Nano 4K 上板通过。Gowin V1.9.11.03 对 `GW1NSR-LV4CQN48PC6/I5` 完成综合/P&R：1,121 LUT、75 ALU、597 FF、781 CLS、9/10 BSRAM。位流为 1,772,984 bytes，SHA-256 `27DF004230162F6D8CBEF2C3201F881B600B5286F6267EAE3BE32F543EE78B84`，`SecurityBit: OFF`；`TA1132` 的 `tck_pad_i` 时钟识别提示仍在。

2026-12-01 第二阶段地址/数据路径优化首轮完成 Gowin 综合/P&R，参数 `ADDRESS_WIDTH=16`、物理 RAM 16 KiB。解压器层级从优化前 522 LUT/255 registers/34 ALU 降为 292 LUT/122 registers/8 ALU；整机 P&R 为 981 LUT、49 ALU、464 FF、672 CLS、9/10 BSRAM。生成位流 SHA-256 `F54305823A37E70CB9803630B5B2B8C37990A998456C9E18DB4504A6F8FB2437`；保留 `TA1132` 的 TCK 时钟识别提示。解压器单元仿真及 Dhrystone 软件启动系统仿真均通过（606 个输出 word 一致）。单测日志位于 `build/tester_delta16_20261201/test.log`；Dhrystone 独立输出位于 `build/tester_dhrystone_20261201/`。此构建未下载或板测；不可与上段已板测旧映像混称。

2026-12-01 第二阶段第二轮控制路径精简完成，删除 `S_WRITE`，FSM 的 7 个有效状态用 3 位编码，并移除 `SOURCE_BASE_ADDR`/`TARGET_BASE_ADDR` 参数；软件需在 START 前配置两个地址寄存器。解压器综合为 268 LUT、120 registers、8 ALU；相对优化前基线减少 254 LUT（48.7%）、135 registers（52.9%）、26 ALU（76.5%）。整机 Gowin P&R 为 936 LUT、49 ALU、462 FF、656 CLS、9/10 BSRAM（8 SP + 1 SDPB）。扩展解压器单测与 Dhrystone 软件启动系统仿真通过，606 个输出 word 一致。P&R 保留 `TA1132` 的 `tck_pad_i` 时钟识别提示。构建产物位于 `build/stonechs_compip_servant_compressed_0.1.0/tangnano4k_compressed/`；当前工作树版本尚未板测、未编程 FPGA。

2026-12-02 MMIO 地址译码优化实测：外层 `servant_mux` 已选择解压器的 `0x60000000..0x7FFFFFFF` 区域，系统内部改为 `compdec_word_adr & 32'h0000_000C` 后比较三个偏移。该改动使解压器层级从 268 降至 253 LUT（120 registers、8 ALU 不变）；整机 P&R 从 936 LUT/656 CLS 降至 870 LUT/614 CLS，49 ALU、462 FF、9/10 BSRAM 不变。P&R 设备和 Gowin 版本同上，生成位流 SHA-256 `ADA58E6AEC6CEED699382A05D7D3AB204E841A8DC7F023B5A7DB261422953D6D`。译码忽略 `[31:4]` 和对齐后的 `[1:0]`，所以寄存器每 16 字节镜像一次；现有地址仍有效，外层窗口没有其他寄存器。Dhrystone 软件启动系统仿真通过（606 个 word 一致），decoder 单测通过。仍有 `TA1132` 警告；该位流未下载或板测。

2026-12-02 评估种子 word-wide 快速装载候选：直接从已缓存的源 `wb_rdt` 整字写入 `instruction`，每次启动省 3 个 seed 字节消费周期。功能回归通过（首条种子 `0x11223344`、首条 patch 后 `0x11AA3344` 正确；Dhrystone 606 个 word 匹配），但解压器 LUT 从 253 增到 283、整机从 870 增到 884，FF/ALU 不变；因 LUT 增加，候选未采用，工作树保留原逐字节 seed RTL。报告副本及日志路径见 `Docs/第二阶段解压器资源优化方案.md`。

2026-12-02 复测 seed RAM 返回直达 `instruction`：仅当 `BUS_SOURCE` 应答来自 `S_SEED` 时，将 `wb_rdt` 直接写入 `instruction` 并紧接着发起目标写；其他源 word 仍缓存到 `source_word_data`。相对 MMIO mask 基线，解压器层级 LUT 253→262（+9），整机 P&R LUT 870→860（-10）；FF 462、ALU 49、BSRAM 9/10 不变，CLS 614→613。Gowin P&R 生成位流 SHA-256 `3090BF0B0C02AA8062A123EBD0B3B60B748D5B6A1A2035BACBBEFDBEB1CA1742`。本轮按用户要求只检查资源，没有重跑仿真；当前 RTL 采用该 seed 应答直达路径，尚未板测。

2026-12-02 将已验证的 813 LUT 最优基线同步到正式工作树：保留 seed RAM 应答整字直达 `instruction`，删除内层不可达的 `S_SEED`/`src_lane` 逐字节赋值，并采用实验确认的 `source_byte` 四路 case、布尔 `first_lane` 与 indexed patch lane。Gowin Education 1.9.11.03 对 GW1NSR-LV4CQN48PC6/I5、ADDRESS_WIDTH=16、16 KiB RAM 完成 P&R：813 LUT、49 ALU、462 FF、569 CLS、9/10 BSRAM；位流 SHA-256 `39A751870B28B164B134947B1A64988D6B901AE829284ED2F091BD193AC02774`。解压器单测通过；Dhrystone 系统仿真通过，606 个输出 word 在 `0x400` 匹配。存在既有 `TA1132` 的 `tck_pad_i` 时钟识别警告；未下载或板测。

2026-12-02 候选 V0.0.2 将 MMIO `SRC_ADDR`/`DST_ADDR` 改为只写，读取这两个寄存器返回 0；软件启动流程只需写入配置，运行中的工作指针不再读回。Gowin Education 1.9.11.03 对 `GW1NSR-LV4CQN48PC6/I5`、`ADDRESS_WIDTH=16`、16 KiB RAM 完成综合/P&R：802 LUT、49 ALU、458 FF、569 CLS、9/10 BSRAM；相较 V0.0.1 基线减少 11 LUT 和 4 FF。位流 SHA-256 `1E07CC7826968CC9D7425B5AD0185D07F6C1CB2F0CC40D4F4A6BD0418E0F6D13`。解压器单测通过，Dhrystone 软件启动系统仿真通过（`0x400` 起 606 个目标 word 匹配）。保留 `TA1132` 的 `tck_pad_i` 时钟识别警告；本候选未下载或板测。


Gowin Programmer 通道 0 对 `GW1NSR-4C` 执行 SRAM Program and Verify，返回 `Verify success`。USER1 分段写入 stage-0（76 bytes/19 words，`0x0000..0x004B`），随后写入 Delta16 流（1,760 bytes/440 words，`0x2000..0x26DF`）；两个区段分别读回成功，第二次装载后 RESUME。等待 Dhrystone 完成后暂停 SERV 读取 mailbox `0x3FFC`，结果为 `0xA0290B08`，20,000 次自检通过；随后恢复 SERV。只改写 FPGA SRAM 和 SERV RAM，未写 Flash。日志在忽略目录 `build/software_boot/board_program.log`、`board_stage0_load.log`、`board_stream_load.log`、`board_result.log`。物理 TCK 未测量。

机器全局 FuseSoC 配置会扫描到额外的 `D:\2026work\FPGASERV` core；项目命令应继续使用根目录 `fusesoc.conf` 隔离 cores root。

## Dhrystone 2.1 RV32I 实际代码流（自动启动历史基线）

以下脚本在自动启动基线下曾用于本机编译、编码并仿真；当前同名脚本已更新为软件启动流程。脚本从 `D:\2026work\FPGASERV\build\dhrystone_rv32i_width1_compare_20261129` 复制 Dhrystone 源码/链接输入到本工程 `build/` 后编译；原 FPGASERV 目录只读。xPack `riscv-none-elf-gcc 15.2.0-1` 的核心 flags：`-std=gnu89 -DTIME -DDHRY_ITERS=20000 -O3 -ffreestanding -fno-builtin -fno-common -fno-strict-aliasing -march=rv32i_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax`。`readelf -A` 实测 ISA 属性为 `rv32i2p1_zicsr2p0`，没有 C 扩展。

```powershell
.\script\test_dhrystone_servant_compressed.ps1
```

从 ELF `.text` 导出 2,423 字节（包含链接在 `.text` 中的只读常量），按 32-bit 指令流补齐为 2,424 字节。最近 16 条历史差分流含 seed 和 `FF` 结束符共 1,759 字节；按 RAM word 打包为 1,760 字节，含终止符和末尾对齐后比 word-padded `.text` 少 27.39%。历史系统 testbench 经 loader 总线装载后逐 word 比较全部 606 个解压字并通过。该仿真未运行完整程序；自动启动基线的实板运行 20,000 次并完成自检。当前软件启动仿真结果见本页上方。完整输入、参数、SHA-256 和结果限制见 `Docs/Dhrystone解压仿真.md`；历史生成物和日志在忽略目录 `build/dhrystone_servant_compressed/`。

## 软件启动镜像构建（当前工作树）

运行 `.\script\build_software_boot_images.ps1`，脚本用 xPack RISC-V GCC 15.2.0-1 编译 1 KiB 内的 stage-0，并把 Dhrystone 链接到 `0x0400` 后提取 `.text`、生成 Delta16 流。2026-12-01 构建得到 stage-0 76 B、`.text` 2,423 B、压缩 RAM 镜像 1,760 B；分别符合 1,024 B、7,168 B 和 7,936 B 分区容量。产物在忽略目录 `build/software_boot/images/`。链接器报告 flat RAM ELF 的 RWX LOAD segment 警告；镜像仍成功生成。该命令只构建软件镜像，不代表 RTL 仿真、综合或板级启动已通过。
