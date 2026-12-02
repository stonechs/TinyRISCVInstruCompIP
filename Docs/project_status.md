# 项目状态

更新日期：2026-12-01

## 近期文档

- 第二阶段解压器优化已完成两轮数据路径/控制精简及本轮 MMIO 地址译码 mask，并通过回归：地址宽度默认 16 位、RAM 为 16 KiB；历史读使用 4 位槽位并处理 64 字节跨块；FSM 7 个状态用 3 位编码，共用 `S_BUS_WAIT`；软件在 START 前写源/目标地址。MMIO 复用 `[3:2]` 两位选择寄存器，使用 `0x0000000C` mask，外层 mux 负责 `0x6...–0x7...` 窗口路由，寄存器每 16 字节镜像。最新 Gowin 解压器层级为 253 LUT/120 寄存器/8 ALU；整机 P&R 为 870 LUT/49 ALU/462 FF/614 CLS。相对上一版整机减少 66 LUT。解压器单测和 Dhrystone 软件启动仿真通过，606 个 word 一致；此版尚未板测。见 `Docs/第二阶段解压器资源优化方案.md`、`Docs/environment.md`。

## 当前目标

开发 RISC-V 指令差分压缩/解压 IP，并把解压路径接入 SERV 系统进行仿真和 FPGA 资源评估。

## 已完成

- 建立本地 Git 仓库。
- 将 `D:\2026work\GoWinJtagLoader` 当前工作树作为源码快照导入 `3part/GoWinJtagLoader/`；快照来源、基线提交和排除项见 `3part/GoWinJtagLoader/THIRD_PARTY.md`。
- 新增 `delta16_ram_decompressor`：字节读压缩流、按 32 位读写共享目标 RAM、用目标区保留完整解压指令并回读最近 16 条作为历史；支持 0 到 4 字节替换、全位图跳过历史读取、`8'hFF` 头部结束标记。
- 先前已验证的 `servant_compressed_system` 基线使用单个 1-bit SERV；JTAG RESUME 后自动解压，收到结束标记后再释放 SERV。2026-12-01 的 Dhrystone 板测记录对应此自动启动基线。
- USER1 JTAG 使用 `JTAG_TCK_SYNC=1`，系统时钟域同步采样；默认同步路径不使用 TCK 延迟链。
- 用 xPack GCC 15.2.0-1 将 Dhrystone 2.1 编译为 RV32I/Zicsr（无 C 扩展）`.text`，16 条历史差分编码；SERV 系统仿真经 loader 总线装入，并核对 606 个输出 word 与原始 `.text` 一致。
- 2026-12-01 Tang Nano 4K 自动启动基线实板测试通过：运行 Dhrystone 20,000 次，mailbox `0xA0290B08` 通过位为 1；结果详见旧板测记录。
- 对齐 `Docs/16指令差分字节流解码方案.md` 与最终 RTL：补充 32 位 RAM word 缓存、参数化地址、实际总线状态和 loader/解码器/CPU 分时启动路径，并更新实板验证状态。
- 已按确认方案切换当前工作树：SERV 软件经 MMIO 设置地址并启动解压；`0x6...–0x7...` 路由给解压器，GPIO 缩至 `0x4...–0x5...`；stage-0 与压缩流由 JTAG 分段装入；解压期间 CPU 保持状态并暂停 RAM 应答。16 KiB RAM 分区已定为 stage-0 `0x0000..0x0400`、目标 `0x0400..0x2000`、压缩源 `0x2000..0x3F00`、临时栈 `0x3F00..0x4000`。不增加软件可配置边界/长度寄存器，结束标志为 `0xFF`，地址/容量和流合法性由软件保证；新启动清除旧 `DONE/ERROR`，不设错误码。RTL、stage-0 汇编、Dhrystone 0x400 链接脚本、镜像构建脚本以及 JTAG CLI `--no-resume` 已写入工作树；软件镜像已由 xPack GCC 15.2.0-1 构建：stage-0 76 B、`.text` 2,423 B、压缩流 1,760 B。
- 软件启动旧版已通过 Verilator、SERV 系统仿真和 Tang Nano 4K 实板测试。第二阶段优化版也已通过扩展后的解压器单测及 Dhrystone 系统仿真（606 个目标 word 一致），并完成 Gowin 综合/P&R；第二阶段版本尚未下载或上板。旧版实板结果与新版本资源分别见 `Docs/environment.md`。
- FuseSoC setup、Verilator 解压器/SERV/Dhrystone/SYNC JTAG 仿真、Gowin 综合 P&R 和 Dhrystone 单板测试均在软件启动改动前的自动启动基线上通过；不能作为当前工作树的回归结果。
- Gowin Education 1.9.11.03 对 `GW1NSR-LV4CQN48PC6/I5` 的综合、布局布线和位流结果对应上述自动启动基线；资源与警告见 `Docs/environment.md`。
- 增加 `tangnano4k_jtag_word_loader.py --base-address` 和 `--no-resume`，支持分别写入 RAM 多个区段并在最后 RESUME；本地改动见 `3part/patches/README.md`。

## 尚未完成 / 限制

- 已验证的软件启动板测基线 P&R 为 1,121 LUT/75 ALU/597 FF；第二阶段最新优化后 P&R 为 870 LUT/49 ALU/462 FF、9/10 BSRAM（8 SP + 1 SDPB）。优化后映像尚未板测。共享 16 KiB RAM 占 8 个 SP BSRAM，SERV RF 占 1 个 SDPB，当前器件仍只余 1 个 BSRAM。
- P&R 有 `TA1132` 警告：`tck_pad_i` 被识别为 clock，但没有创建时钟对象。USER1 RTL 配置为系统时钟同步采样；虽已通过功能板测，仍需检查外部 TCK 到同步采样器的数据约束和频率裕量。
- 第二阶段最新优化版已通过综合、布局布线、解压器单测和 Dhrystone 系统仿真；该版由软件负责合法地址/流，软件须在 START 前配置源/目标地址，未实现坏地址和非法历史距离保护。MMIO 在 `0x6...–0x7...` 窗口内每 16 字节镜像寄存器。该版本尚未实板验证；物理 TCK 时序仍未测量。
- 本次仅将位流配置到 FPGA SRAM，未写 Flash；掉电后需要重新配置。

## 下一步

1. 审核 `tck_pad_i` 同步输入的时序约束，并根据板上 JTAG TCK 速率评估裕量。
2. 如需报告 Dhrystone 绝对性能，需独立测量板上系统时钟；当前 cycle mailbox 读数不能替代实测频率。

## 仓库状态

本地仓库位于 `main`；SERV 集成基线为 `f91cfd3`，Dhrystone 实际代码流验证提交为 `00c73e0`，Tang Nano 4K 实板验证和 SRAM 位流构建修正提交为 `fe43784`。未进行远程 push。
