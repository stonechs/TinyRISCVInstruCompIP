# Instruction Compression IP

该工程用于开发 RISC-V 指令差分压缩/解压 RTL，并在 SERV 系统中评估集成与资源开销。

## 目录

- `SRC/`：本工程的压缩/解压 RTL。
- `Docs/`：架构方案、状态记录和验证说明。
- `3part/GoWinJtagLoader/`：从本机 GoWinJtagLoader 工作树导入的 SERV/Servant 与 Tang Nano 4K 验证环境源码快照；来源和快照范围见其 `THIRD_PARTY.md`。
- `build/`：本地生成的仿真、综合和实现输出，不纳入版本控制。

## 当前状态

已集成单核、1-bit SERV；USER1 JTAG 采用同步系统时钟采样。16 KiB 共享 RAM 由 JTAG 装入压缩流，RESUME 后解码器接管 RAM，将指令展开到低 8 KiB，目标区同时作为最近 16 条指令的历史参考；压缩流默认放在高 8 KiB，地址均可由 RTL 参数配置。解码到头部状态下的 `8'hFF` 后才释放 SERV。系统仿真现已用真实编译的 Dhrystone 2.1 RV32I `.text` 验证完整逐字解压。方案和当前实现状态见 `Docs/16指令差分字节流解码方案.md`、`Docs/Dhrystone解压仿真.md` 与 `Docs/project_status.md`。

当前仿真、Tang Nano 4K Gowin 综合/布局布线及 Dhrystone 2.1 实板解压和自检均已通过。板测范围、证据和剩余限制见 `Docs/environment.md` 与 `Docs/Dhrystone解压仿真.md`。

## 验证环境入口

SERV 环境的依赖、仿真、构建和板级操作说明见 [`3part/GoWinJtagLoader/README.md`](3part/GoWinJtagLoader/README.md) 及其 `AGENTS.md`。FuseSoC setup 命令和本机验证结果见 [`Docs/environment.md`](Docs/environment.md)。项目根目录的 `fusesoc.conf` 用于隔离机器级 core 库；命令显式指定 `3part/GoWinJtagLoader` 为 cores root。板级脚本可能写入 FPGA SRAM，运行前须确认操作范围。

## 集成构建

单核 1-bit SERV + 同步 USER1 JTAG + 压缩启动的本地综合/P&R 命令：

```powershell
.\script\build_servant_compressed.ps1
```

本地输入 `.bin` 下载到默认压缩源区 `0x2000` 的命令：

```powershell
python .\3part\GoWinJtagLoader\script\tangnano4k_jtag_word_loader.py .\path\image.bin --base-address 0x2000
```

此命令会连接 Tang Nano 4K 并写入板上 SERV RAM；构建脚本只产生本地位流，不会自行编程 FPGA。综合/P&R 结果不等同于实板验证。

Dhrystone 固件编译、16 条历史指令编码和逐字解压仿真：

```powershell
.\script\test_dhrystone_servant_compressed.ps1
```

生成物写入忽略的 `build/dhrystone_servant_compressed/`。该仿真验证 loader 装载、解压完成、CPU 复位释放和整个 `.text` 写回一致；不运行完整 20,000 次 Dhrystone 跑分。
