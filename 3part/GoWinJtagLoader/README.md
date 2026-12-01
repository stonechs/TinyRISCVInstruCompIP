# GoWinJtagLoader

Tang Nano 4K USER1 JTAG RAM loader 与可复用 RTL IP 的独立整理副本。通用 USER1/USER2 扫描协议、Wishbone-like RAM master、Gowin `GW_JTAG` 适配、SERV 板级集成、PC 端 D2XX/MPSSE CLI、仿真测试和记录文档均已放入本目录。

## 快速入口

- [`doc/JTAG极简加载IP接口与使用说明.md`](doc/JTAG极简加载IP接口与使用说明.md)：接口、协议、USER2 状态和 CLI 操作说明。
- [`examples/jtag_user1_word_loader_ip_example.v`](examples/jtag_user1_word_loader_ip_example.v)：无 Gowin 原语依赖的最小 IP 接线示例。
- [`servant/servant_tangnano4k_word_loader.v`](servant/servant_tangnano4k_word_loader.v)：Tang Nano 4K + SERV + 16 KiB RAM 的板级顶层。
- [`script/tangnano4k_jtag_word_loader.py`](script/tangnano4k_jtag_word_loader.py)：主机端 `.bin` 加载、逐字读回和状态检查 CLI。
- [`samples/blinky.bin`](samples/blinky.bin)：44 字节示例程序；来源工程记录过通过 JTAG loader 下载和回读。
- [`doc/project_status.md`](doc/project_status.md)：本副本的范围、验证记录和依赖状态。
- [`doc/Agent交接说明.md`](doc/Agent交接说明.md)：可交给新 Agent 的项目背景、执行约定和验证边界。

## 主机端使用

先确认 FPGA 已经运行包含 USER1 loader 的位流，再执行：

```powershell
python .\script\tangnano4k_jtag_word_loader.py .\samples\blinky.bin
```

查看选项：

```powershell
python .\script\tangnano4k_jtag_word_loader.py --help
```

CLI 使用 Tang Nano 4K 板载 BL702 的 D2XX/MPSSE 兼容接口。输入为 1–16 KiB raw `.bin`；短文件只补齐到 4 字节边界。默认流程会挂起 SERV、下载并逐 word 回读比对、检查 USER2 错误位，成功后恢复 SERV。失败时若 HOLD 已生效，SERV 会保持挂起。

## 仿真和离线检查

需要 Verilator、C++ 编译器及 Python 3：

```powershell
python .\script\test_tangnano4k_jtag_word_loader_cli.py
.\script\test_jtag_user1_word_loader_sync.ps1 -OutputDir build\sync_test
.\script\test_jtag_user1_word_loader_sync_matrix.ps1 -OutputDir build\sync_matrix
.\script\test_tangnano4k_jtag_word_loader_system.ps1 -OutputDir build\system_test -ServWidth 1 -ServCompress 1
```

测试输出写到忽略目录 `build/`。末位标记方案的重点 RTL 测试为同步 USER1 扫描、HOLD 和 RAM continuation 读回；系统仿真再覆盖 SERV 集成路径。

## Tang Nano 4K 构建

板级构建依赖 Gowin Education、FuseSoC/Edalize 和本目录所带的 SERV/servile 源快照。先将本目录注册为 FuseSoC library（每台机器只需一次）：

```powershell
fusesoc library add GoWinJtagLoader .
```

如果 `fusesoc` 命令未加入 PATH，可使用本机 Python Scripts 目录中的 `fusesoc.exe` 完成注册。也可用 `fusesoc --cores-root . run --setup --target=tangnano4k servant` 单独检查 FuseSoC 工程展开；此命令只生成构建输入，不运行 Gowin P&R。

再构建 SRAM 位流：

```powershell
.\script\build_tangnano4k_jtag_word_loader.ps1 `
  -OutputDir build\tangnano4k `
  -WithCSR 0 -ServWidth 1 -ServCompress 0 `
  -JtagTckSync 1 -JtagTckDelayStages 0 `
  -SecurityBit 0
```

所有 Tang Nano 4K 构建入口默认使用 27 MHz 系统时钟；构建脚本也可用 `-SysClockMHz 54` 显式选择 54 MHz。脚本使用本机 Gowin 安装路径（可通过 `-GowinRoot` 指定），并默认按 1 MHz 约束 `tck_pad_i`（可通过 `-JtagTckMHz` 指定目标 TCK）。`-SecurityBit 0` 关闭 Gowin 配置 SRAM 的 Security Bit，使 Programmer 可执行 SRAM 回读校验；设置为 1 时位流不可读回/校验。当前跨时钟 setup/hold 路径仍需结合 CDC 结构评估；构建通过不等于时序签核、位流已下载或通过实板验证。

板级验收脚本 `script/test_tangnano4k_jtag_word_loader_board.ps1` 会对 FPGA 配置 SRAM 编程，并通过 JTAG 写入/回读片内 RAM；它不写 Flash。执行前确认连接的是目标板，日志保存在 `build/`。

```powershell
.\script\test_tangnano4k_jtag_word_loader_board.ps1 -Bitstream build\tangnano4k\impl\pnr\project.fs
```

该板测流程在 SRAM Program and Verify 通过后，会先运行 JTAG loader 环回冒烟测试，再下载并逐字读回指定 `.bin`。单独测试已运行的 loader 时，可执行：

```powershell
python .\script\test_tangnano4k_jtag_word_loader_smoke.py --channel 0
```

冒烟测试覆盖 RAM 起始地址和末尾地址 `0x3FFC` 的 8 个数据模式，保存并恢复被测的 8 个 SERV RAM word；测试阶段包含 D2XX 初始化和 HOLD/恢复，要求总耗时不超过 5 秒。失败时若 RAM 恢复未确认，SERV 会保持挂起。

## 文件布局

- `servant/`：loader RTL、Gowin PHY 适配和 Tang Nano 4K/SERV 集成。
- `rtl/`、`servile/`：SERV 仿真及板级构建所需的 CPU 源码快照。
- `bench/`、`script/`：testbench、仿真/离线/板测脚本和主机工具。
- `examples/`、`samples/`：通用 IP 接线示例和 `.bin` 演示程序。
- `doc/`：接口、需求、阶段计划、资源和历史验证记录。

这是从 FPGASERV v0.0.55 复制整理出的项目，不是独立重新验证或重新发布的硬件版本。复制保留了源文件和验证记录；后续修改请以本项目中的实际构建和测试结果更新状态页。
