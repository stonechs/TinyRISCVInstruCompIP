# 项目状态

更新日期：2026-12-01

## 当前目标

开发 RISC-V 指令差分压缩/解压 IP，并把解压路径接入 SERV 系统进行仿真和 FPGA 资源评估。

## 已完成

- 建立本地 Git 仓库。
- 将 `D:\2026work\GoWinJtagLoader` 当前工作树作为源码快照导入 `3part/GoWinJtagLoader/`；快照来源、基线提交和排除项见 `3part/GoWinJtagLoader/THIRD_PARTY.md`。
- 新增 `delta16_ram_decompressor`：字节读压缩流、按 32 位读写共享目标 RAM、用目标区保留完整解压指令并回读最近 16 条作为历史；支持 0 到 4 字节替换、全位图跳过历史读取、`8'hFF` 头部结束标记。
- 新增 `servant_compressed_system` 和 Tang Nano 4K top：固定使用单个 SERV 实例且默认 `SERV_WIDTH=1`；JTAG 装载期间 SERV 保持复位，RESUME 后解压器独占 RAM，收到结束标记后释放 SERV。
- USER1 JTAG 使用 `JTAG_TCK_SYNC=1`，系统时钟域同步采样；默认同步路径不使用 TCK 延迟链。
- 用 xPack GCC 15.2.0-1 将 Dhrystone 2.1 编译为 RV32I/Zicsr（无 C 扩展）`.text`，16 条历史差分编码；SERV 系统仿真经 loader 总线装入，并核对 606 个输出 word 与原始 `.text` 一致。
- 2026-12-01 Tang Nano 4K 实板测试通过：已配置 SRAM 位流、USER1 下载压缩镜像、RESUME 解压并运行 Dhrystone 20,000 次；结果 mailbox `0xA0290B08` 的通过位为 1。
- FuseSoC setup、解压器 Verilator 仿真、固定指令 SERV 集成仿真、Dhrystone 整段解压仿真、同步 USER1 JTAG Verilator 仿真和 CLI 离线测试均通过。
- Gowin Education 1.9.11.03 对 `GW1NSR-LV4CQN48PC6/I5` 完成综合、布局布线和位流生成；资源与警告见 `Docs/environment.md`。
- 增加 `tangnano4k_jtag_word_loader.py --base-address`，用于把压缩 bin 装入源区 `0x2000`；本地改动见 `3part/patches/README.md`。

## 尚未完成 / 限制

- Gowin P&R 报告显示 867 LUT、144 ALU、592 FF、9/10 BSRAM；其中共享 16 KiB RAM 占 8 个 SP BSRAM，SERV RF 占 1 个 SDPB。当前器件只余 1 个 BSRAM。
- P&R 有 `TA1132` 警告：`tck_pad_i` 被识别为 clock，但没有创建时钟对象。USER1 RTL 配置为系统时钟同步采样；虽已通过功能板测，仍需检查外部 TCK 到同步采样器的数据约束和频率裕量。
- 本次仅将位流配置到 FPGA SRAM，未写 Flash；掉电后需要重新配置。

## 下一步

1. 审核 `tck_pad_i` 同步输入的时序约束，并根据板上 JTAG TCK 速率评估裕量。
2. 如需报告 Dhrystone 绝对性能，需独立测量板上系统时钟；当前 cycle mailbox 读数不能替代实测频率。

## 仓库状态

本地仓库位于 `main`；SERV 集成基线为 `f91cfd3`，Dhrystone 实际代码流验证提交为 `00c73e0`，Tang Nano 4K 实板验证和 SRAM 位流构建修正提交为 `fe43784`。未进行远程 push。
