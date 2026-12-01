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

当前 FuseSoC core：`stonechs:compip:servant_compressed:0.1.0`，target：`tangnano4k_compressed`。构建默认实例化一个 1-bit SERV（`SERV_WIDTH=1`），并将 `JTAG_TCK_SYNC=1`、`JTAG_TCK_DELAY_STAGES=0` 传入 Gowin USER1 loader。16 KiB RAM 分区为目标指令区 `0x0000..0x1FFF` 和压缩源区 `0x2000..0x3FFF`；构建参数允许修改基址和限址。

集成次序：JTAG loader 在 HOLD 期间将 32-bit RAM words 写入源区；检测 HOLD 下降沿后，解压器独占 RAM，从源区逐字节解析压缩流，在目标区写入 32-bit 指令并从目标区读取最近历史；只在 HEADER 状态识别 `8'hFF` 结束，然后解除 SERV reset。JTAG PC CLI 可用 `--base-address 0x2000` 定位压缩镜像。

本轮验证命令（2026-12-01）：

```powershell
.\script\test_delta16_ram_decompressor.ps1
.\script\test_servant_compressed_system.ps1
.\3part\GoWinJtagLoader\script\test_jtag_user1_word_loader_sync.ps1
.\script\build_servant_compressed.ps1
```

Verilator 测试通过：差分 seed/替换/结束符；JTAG loader 总线装入后检测 RESUME 并完成 SERV 启动；同步 USER1 TCK 采样、HOLD 和 RAM continuation 读回；实际编译的 Dhrystone RV32I `.text` 通过 loader 总线装入后完整解压，606 个目标 word 逐项一致。系统 testbench 模拟 loader Wishbone 总线；USER1 TAP 同步逻辑由单独的同步 JTAG testbench 覆盖，尚无将物理 JTAG TAP 和解压系统放进同一个 testbench 的端到端测试。

Gowin 对器件 `GW1NSR-LV4CQN48PC6/I5` 的综合与 P&R 成功，工具版本 V1.9.11.03 Education。报告资源：867 LUT、144 ALU、592 FF、682 CLS、9/10 BSRAM（8 SP + 1 SDPB）、7 I/O。构建脚本在 `run pnr` 前设置 `set_option -bit_security 0`，以允许本板 SRAM Program and Verify。最终输出 `build/stonechs_compip_servant_compressed_0.1.0/tangnano4k_compressed/impl/pnr/project.fs` 为 1,772,984 bytes，SHA-256 `06BE6789E9B6080063328AE5E8B552CD71A21D3ADD8A33F1B34AFD168673BE9E`，头部确认 `SecurityBit: OFF`。P&R 日志仍有 `TA1132`：`tck_pad_i` 被判为时钟但没有创建 clock object；系统时钟约束为 27 MHz。物理 TCK 未测量，不能据此声称外部 TCK 时序签核。

2026-12-01 Tang Nano 4K 板测通过：Gowin Programmer 在 USB Debugger 通道 0、2.5 MHz 下对 `GW1NSR-4C` 执行 SRAM Program and Verify，返回 `Verify success`。随后 USER1 将 Dhrystone Delta16 镜像（1,760 bytes，440 words）写入 SERV RAM `0x2000..0x26DF`，读回逐 word 一致并发出 RESUME。SERV 解压并运行 Dhrystone 2.1 的 20,000 次循环；经 USER1 暂停后从 mailbox `0x3FFC` 读到 `0xA0290B08`，最高位通过标志为 1，低 31 位 cycle 计数为 539,560,712；读取后已恢复 SERV。此次只配置 FPGA SRAM 并写入 SERV RAM，没有写 Flash。板测日志位于忽略目录 `build/tangnano4k_dhrystone_program.log`、`build/tangnano4k_dhrystone_load.log`；结果细节见 `Docs/Dhrystone解压仿真.md`。

机器全局 FuseSoC 配置会扫描到额外的 `D:\2026work\FPGASERV` core；项目命令应继续使用根目录 `fusesoc.conf` 隔离 cores root。

## Dhrystone 2.1 RV32I 实际代码流

运行以下 PowerShell 命令即可在本机重新编译、编码并仿真。脚本从 `D:\2026work\FPGASERV\build\dhrystone_rv32i_width1_compare_20261129` 复制 Dhrystone 源码/链接输入到本工程 `build/` 后编译；原 FPGASERV 目录只读。xPack `riscv-none-elf-gcc 15.2.0-1` 的核心 flags：`-std=gnu89 -DTIME -DDHRY_ITERS=20000 -O3 -ffreestanding -fno-builtin -fno-common -fno-strict-aliasing -march=rv32i_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax`。`readelf -A` 实测 ISA 属性为 `rv32i2p1_zicsr2p0`，没有 C 扩展。

```powershell
.\script\test_dhrystone_servant_compressed.ps1
```

从 ELF `.text` 导出 2,423 字节（包含链接在 `.text` 中的只读常量），按 32-bit 指令流补齐为 2,424 字节。最近 16 条历史差分流含 seed 和 `FF` 结束符共 1,759 字节；按 RAM word 打包为 1,760 字节，含终止符和末尾对齐后比 word-padded `.text` 少 27.39%。系统 testbench 经 loader 总线装载后逐 word 比较全部 606 个解压字并通过。仿真未运行完整程序；实板运行 20,000 次并完成自检。完整输入、参数、SHA-256 和结果限制见 `Docs/Dhrystone解压仿真.md`；所有生成物和日志均在忽略目录 `build/dhrystone_servant_compressed/`。
