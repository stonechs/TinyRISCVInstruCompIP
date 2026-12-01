# SERV RAM Capture 后递增地址功能点详细修改说明书

## 目标

移除 RAM controller 的 32 位 `o_read_data` 缓存，同时不修改 RAM 输出寄存器在 CYC 空闲期间的更新方式。读 ACK 后暂缓地址自增；下一次 USER1 Capture/Shift 接收当前读数据后，再推进到下一 word 地址。

## 根因

- SERV RAM 在系统时钟沿持续把 `mem[addr]` 更新到 BSRAM 输出寄存器，即使 Wishbone CYC 已撤销。
- RAM controller 当前在读 ACK 后立即递增 `word_address`，导致 BSRAM 输出在空闲周期转到下一 word。
- 如果取消 32 位 `o_read_data` 缓存并在之后的 Capture 直接采样 `i_wb_rdt`，就会读到已递增的下一个 word。

## 修改方案

1. 在修改 RTL 前保存本说明。
2. 成功读 ACK 时保持 `word_address` 不变，并置位一位 `read_address_increment_pending`；成功写 ACK 仍按原逻辑立即递增地址。
3. 在有效 USER1 Capture/Shift 帧首次从 `SCAN_IDLE` 转入 `SCAN_SHIFT` 的系统时钟沿，同拍将当前 `i_wb_rdt` 装入已有 `scan_shift_user1`，随后在该沿递增 `word_address` 并清除 pending 标志。
4. RAM 输出端继续自由运行。Capture 沿 RAM 读取旧地址；随后新地址生效，BSRAM 输出在后续时钟更新为下一 word。扫描寄存器已保存刚读出的 word，不会被覆盖。
5. 若帧因 `token_busy` 被丢弃，不消费地址递增标志；下一次真正接受的 USER1 Capture 再推进地址。
6. 地址范围、最高地址、READ_DATA_END、SET_ADDR、写 ACK、ERR 和忙时丢新帧语义与原协议保持一致。

## 验收标准

- RAM controller 12/16 位地址范围及地址递增测试通过。
- Verilator 同步 USER1 仿真 USER2 宽度 8/33 通过，覆盖连续读回、最高地址、忙时丢帧和错误路径。
- Gowin 27 MHz P&R 通过，确认没有恢复 32 位 `o_read_data` 缓存且 BSRAM 数量不增加。
- 同步仿真通过后再上板验证；只写 FPGA 配置 SRAM 和 SERV RAM，不写 Flash。
