# 架构决策

更新日期：2026-12-01

## 使用单核 1-bit SERV

Tang Nano 4K 验证顶层只实例化一个 SERV，内部 datapath 宽度设为 1 bit（`SERV_WIDTH=1`）；不使用 QERV/4-bit datapath 或多核配置。SERV 的 RESET PC 为 0，故默认解压目标地址从 0 开始。

## 同步 USER1 JTAG

USER1 loader 设置 `JTAG_TCK_SYNC=1`，将 TAP TCK/TDI/捕获/更新等信号同步采样到系统时钟域；`JTAG_TCK_DELAY_STAGES=0`，不使用原来的组合延迟链。该设置已有同步 JTAG RTL 仿真覆盖。Gowin P&R 报告仍提示输入 `tck_pad_i` 被识别为 clock 但没有创建 clock object，因此外部 TCK 到同步采样的时序约束仍需复核。

## 单 RAM 分时共享

SERV、JTAG loader 和解压器共用一块 16 KiB `servant_ram`。仲裁优先级为 JTAG loader、解压器、SERV：

1. JTAG HOLD 期间 SERV reset，loader 可写压缩源区。
2. 检测 `loader_hold` 下降沿后，解压器接管 RAM，CPU 继续保持 reset。
3. 解压器读取源区字节流，把指令整字写到目标区；历史指令也从目标区读取，不另建 16×32-bit 历史 RAM。
4. HEADER 状态收到 `8'hFF` 后完成解压，再释放 SERV。

默认内存图：源区 `[0x2000, 0x4000)`，目标区 `[0x0000, 0x2000)`。基址和限址使用 Verilog 参数配置；两区不可重叠，目标区需 4 字节对齐。16 KiB 内存总量有限，目标区大小也限制可解压程序的最大尺寸。

## 流结束标记和全位图记录

`8'hFF` 仅在等待记录头的状态保留为结束标记；种子和替换数据里的 `8'hFF` 都是普通字节。编码器必须将原本会编码为 `8'hFF` 的“距离 15、位图全 1”改写成任意合法距离的全位图头（当前取 `8'h0F`），因为全位图记录不读取历史。全位图记录直接收 4 个替换字节并整字写回，省掉目标区读。

## 同步 RAM 和串行压缩输入

RAM 是 32-bit word 接口。压缩流按字节解释，解码器缓存一次读出的 32-bit source word 后选 byte lane，跨 word 边界时再发新读取；目标写操作每次写回一整条 32-bit 指令。此 RAM master 为单事务状态机，解压期间 CPU 和 JTAG 都不访问 RAM。

## 验证边界

Verilator 单元/系统仿真、Gowin 综合与 P&R 分开记录。系统 testbench 模拟 loader bus 写入并检查实际目标 RAM 和 CPU reset 释放；USER1 同步 JTAG TAP 行为由第三方专用 testbench 分开测试。目前没有物理 JTAG 到 CPU 的单一端到端仿真，也没有实板验证。
