# USER1 单缓冲溢出处理功能点详细修改说明书

## 目标

删除独立的 33-bit `token_mailbox`。使用现有 33-bit USER1 扫描寄存器同时保存待处理 token，减少重复数据寄存器；总线请求期间保证 token/写数据稳定。

## 缓冲与过载行为

- `scan_shift_user1` 是唯一 33-bit token 缓冲。Update-DR 被系统域接受后置 `token_valid` 脉冲和缓冲占用状态，RAM 控制器直接读取该寄存器。
- 缓冲占用覆盖 token 控制命令处理、RAM 请求 CYC 等待以及 ACK/ERR 完成；若无 RAM 请求，控制命令完成后释放占用。
- 缓冲占用时保留老帧。新 USER1 Capture 到来即进入整帧丢弃状态，直到 qualifier 退出/Update；新帧不改变扫描寄存器、token 数据或当前总线请求，并置 sticky `OVERFLOW` 一次。
- RAM `CYC/ADR/DAT/WE/SEL` 在 ACK/ERR 前保持稳定。ACK/ERR 被消费后释放缓冲；ERR 另置 `WB_ERROR`。
- 忙时到来的 `RESUME_SERV` 作为被丢弃的新帧处理：置 `OVERFLOW`，SERV 保持 HOLD，主机空闲后可重试。不可为接受 RESUME 而中止正在进行的 RAM 请求。
- 无主机反压/重试；OVERFLOW 报告发生丢帧。HOLD 新会话按现有协议清 sticky error。

## 修改范围

- `servant/jtag_user1_word_loader_sync_ip.v`：移除 mailbox 寄存器，增加/复用占用与整帧丢弃状态，RAM/IP/control 直接取 USER1 扫描寄存器。
- USER2 DEBUG_TRACE 的高位 trace 若依赖 mailbox，应改读扫描寄存器，但须仅在不会覆盖待处理 token 时采样；普通 8-bit USER2 不受影响。
- `bench/jtag_user1_word_loader_sync_tb.v`：增加延迟 ACK 期间第二帧被丢弃、首帧数据稳定且最终完成；覆盖 ACK、ERR、busy RESUME 与 overflow 清除。

## 验收

1. 原 33-bit USER1 token、USER2 8/33 位状态/trace、RAM 连续写读回归通过。
2. 人为延迟 ACK 时输入第二 token：旧 token 的 CYC/ADR/DAT 稳定至完成，第二 token 未执行，OVERFLOW 置位。
3. 延迟 ACK 时送 RESUME：SERV 仍 HOLD、请求稳定、OVERFLOW 置位；空闲后可正常 RESUME。
4. ACK/ERR 均能释放单缓冲；ERR 不推进地址且置 WB_ERROR。
5. Gowin 综合报告确认 mailbox 33 FF 消失，记录缓冲/状态逻辑新增后的净 LUT/FF 变化。

## 不在本项范围

不改变 33-bit USER1 协议、USER2 状态字、RAM word-address 算法、RAM 总线握手或主机 CLI 的固定空闲 TCK 数。

## 实施结果

- 同步系统时钟扫描 IP 已移除独立 33-bit `token_mailbox`，RAM 控制器直接读取扫描寄存器；占用期间扫描寄存器锁定。
- 延迟 ACK 专项仿真通过：忙时 RESUME 新帧被整体丢弃并置 OVERFLOW，旧请求地址/数据保持，SERV 保持 HOLD；放开 ACK 后原写请求完成。
- 此变更针对当前板级默认的系统时钟同步采样路径。`JTAG_TCK_SYNC=0` 下通用 TCK 域扫描 core 的 mailbox/CDC 路径未在本次移除。
- loader 综合层级净资源为 124 LUT/131 FF，整机 P&R 为 736 LUT/389 FF；合并 token mailbox、USER2 缩宽和 word-address 改造共同影响结果，详见资源优化记录。
