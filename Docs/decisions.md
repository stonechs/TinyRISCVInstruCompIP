# 架构决策

更新日期：2026-12-01

## 单核 1-bit SERV

Tang Nano 4K 验证顶层只实例化一个 SERV，内部 datapath 宽度设为 1 bit（`SERV_WIDTH=1`）；不使用 QERV/4-bit datapath 或多核配置。

## 同步 USER1 JTAG

USER1 loader 设置 `JTAG_TCK_SYNC=1`，将 TAP TCK/TDI/捕获/更新等信号同步采样到系统时钟域；`JTAG_TCK_DELAY_STAGES=0`，不使用原来的组合延迟链。该设置有独立同步 JTAG RTL 仿真覆盖。Gowin P&R 报告仍提示输入 `tck_pad_i` 被识别为 clock 但没有创建 clock object，因此外部 TCK 到同步采样的时序约束仍需复核。

## 软件启动解压与共享 RAM 分区

采用 JTAG 分段装入、未压缩 stage-0 软件启动解压。JTAG HOLD 期间 SERV 保持 reset；先写 stage-0，再写压缩流，RESUME 后 CPU 从 reset vector 0 执行 stage-0。软件通过 MMIO 写 `SRC_ADDR`、`DST_ADDR` 和 `CTRL.START`；两个地址寄存器只写，读回为 0，不暴露内部工作指针。解压器取得共享 RAM 后不复位 SERV，而是在下一次 SERV RAM 请求处暂停应答；解压结束后 CPU 保留 PC/寄存器状态继续执行，读取 DONE/ERROR 并跳到应用入口。CPU 忙时不轮询 BUSY。

16 KiB RAM 固定分区如下（区间末址不含）：

| 地址范围 | 用途 |
|---|---|
| `0x0000..0x0400` | 未压缩 stage-0 |
| `0x0400..0x2000` | 解压目标，默认 `DST_ADDR=0x0400` |
| `0x2000..0x3F00` | 压缩流，默认 `SRC_ADDR=0x2000` |
| `0x3F00..0x4000` | stage-0 临时栈，`SP=0x4000` |

压缩流结束标记 `8'hFF` 是正常终止条件；不设置长度或边界配置寄存器。第二阶段优化后，软件负责源/目标地址、镜像容量及压缩流格式合法性，硬件不再做源/目标范围或历史距离保护。解压完成后，压缩源区域可以复用为应用 `.bss`/运行数据；应用必须按 `0x0400` 链接并安排自身栈。Dhrystone 的实际 `.text`、压缩流和 `.bss` 映像已用于确认此布局容量。

## 第二阶段解压器地址及数据通路缩减

地址参数 `ADDRESS_WIDTH` 表示字节地址位宽，默认 16 位；物理 RAM 保持 16 KiB。源起始地址 4 字节对齐，目标起始地址 64 字节对齐。源、目标工作指针内部保存 `ADDRESS_WIDTH-2` 位 word address；目标历史槽为 4 位，引用跨过 64 字节窗口时只对高地址段减 1。源 word 缓存不保存地址标签，patch 逐 byte lane 更新 instruction，Wishbone 地址/写数据由稳定工作寄存器组合产生，不另设 `wb_adr`、`wb_dat` 寄存器。

控制/状态采用 MMIO byte lane：CTRL 写 byte 0，STATUS 读 byte 1。每次新启动被接受时自动清除上次 DONE/ERROR；不提供软件清状态位或 ERROR_CODE。

SERV `servant_mux` 将 `0x6...–0x7...` 从 GPIO 地址段切出作为解压器 MMIO，GPIO 使用 `0x4...–0x5...`。需保留本地 `servant_mux`/`servant` 适配补丁记录；未启用 `with_compdec` 的其他 SERV 实例保持原 GPIO 映射。

## 指令差分流格式

`8'hFF` 仅在等待记录头的状态保留为结束标记；种子和替换数据里的 `8'hFF` 都是普通字节。编码器必须将原本会编码为 `8'hFF` 的“距离 15、位图全 1”改写成任意合法距离的全位图头（当前取 `8'h0F`），因为全位图记录不读取历史。全位图记录直接收 4 个替换字节并整字写回，省掉目标区读。

RAM 是 32-bit word 接口。压缩流按字节解释，解码器缓存一次读出的 32-bit source word 后选 byte lane，跨 word 边界时再发新读取；目标写操作每次写回一整条 32-bit 指令。目标区本身作为最近 16 条历史指令，不另建历史 RAM。

## 验证边界

软件启动未优化基线已通过 Verilator 解压器单测、stage-0/MMIO 启动的 SERV 系统仿真、Gowin 综合/P&R 和 Tang Nano 4K 实板验证。第二阶段资源优化版通过扩展解压器单测、Dhrystone 系统仿真（606 个 `.text` word 逐字一致）及 Gowin 综合/P&R，尚未实板验证。此前自动启动方案的验证数据在 `Docs/environment.md` 与 `Docs/Dhrystone解压仿真.md` 中单独标记。

物理 USER1 TAP 与完整软件启动/解压系统尚未放入同一个 RTL 端到端 testbench；Gowin 仍报告 `TA1132`，外部 TCK 没有独立测量，需继续审查时序约束。解压器错误地址和错误状态的单独覆盖仍待补齐。
