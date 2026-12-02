# Instruction Compression IP

该工程用于开发 RISC-V 指令差分压缩/解压 RTL，并在 SERV 系统中评估集成与资源开销。

## 目录

- `SRC/`：本工程的压缩/解压 RTL。
- `Docs/`：架构方案、状态记录和验证说明。
- `3part/GoWinJtagLoader/`：从本机 GoWinJtagLoader 工作树导入的 SERV/Servant 与 Tang Nano 4K 验证环境源码快照；来源和快照范围见其 `THIRD_PARTY.md`。
- `build/`：本地生成的仿真、综合和实现输出，不纳入版本控制。

## 当前状态

当前工作树使用软件启动式解压：JTAG 分段装入未压缩 stage-0 和压缩流，RESUME 让 SERV 执行 stage-0，软件经 MMIO 配置地址并启动解码器。16 KiB RAM 分区为 stage-0 `0x0000..0x0400`、解压目标 `0x0400..0x2000`、压缩流 `0x2000..0x3F00`、stage-0 临时栈 `0x3F00..0x4000`；目标区仍作为最近 16 条指令的历史参考。该软件启动路径已通过 Verilator 解压器及 SERV 系统仿真、Gowin 综合/P&R 和 Tang Nano 4K SRAM 板测；Dhrystone 2.1 20,000 次自检通过。板测后仍需复核 `tck_pad_i` 时序约束。方案和状态见 `Docs/16指令差分字节流解码方案.md`、`Docs/project_status.md`；完整验证记录见 `Docs/Dhrystone解压仿真.md` 与 `Docs/environment.md`。

此前的 JTAG RESUME 自动解压版本也有单独的仿真、综合/P&R 与板测历史记录；当前结果和旧基线已在验证文档中分开说明。

## 验证环境入口

SERV 环境的依赖、仿真、构建和板级操作说明见 [`3part/GoWinJtagLoader/README.md`](3part/GoWinJtagLoader/README.md) 及其 `AGENTS.md`。FuseSoC setup 命令和本机验证结果见 [`Docs/environment.md`](Docs/environment.md)。项目根目录的 `fusesoc.conf` 用于隔离机器级 core 库；命令显式指定 `3part/GoWinJtagLoader` 为 cores root。板级脚本可能写入 FPGA SRAM，运行前须确认操作范围。

## 集成构建

单核 1-bit SERV + 同步 USER1 JTAG + 软件启动解压的本地综合/P&R 命令：

```powershell
.\script\build_servant_compressed.ps1
```

构建 stage-0 和按 `0x0400` 链接的 Dhrystone 软件启动镜像：

```powershell
.\script\build_software_boot_images.ps1
```

分两次把 stage-0 与压缩流装入 SERV RAM，先保持 CPU，第二次 RESUME：

```powershell
python .\3part\GoWinJtagLoader\script\tangnano4k_jtag_word_loader.py .\build\software_boot\images\stage0.bin --base-address 0 --no-resume
python .\3part\GoWinJtagLoader\script\tangnano4k_jtag_word_loader.py .\build\software_boot\images\dhrystone.delta16.bin --base-address 0x2000
```

JTAG 命令会写板上 SERV RAM；不会配置 FPGA 或写 Flash。上述软件启动流程已在 Tang Nano 4K 完成 SRAM 位流配置、分段下载和 Dhrystone 自检，细节见验证记录。

软件启动式 Dhrystone 解压仿真命令：

```powershell
.\script\test_dhrystone_servant_compressed.ps1
```

生成物写入忽略的 `build/software_boot/`。仿真装入 stage-0 和压缩流，实际执行 stage-0 的 MMIO 启动指令，并核对完整 `.text` 解压结果；完整 20,000 次 Dhrystone 自检则已在实板上通过。
