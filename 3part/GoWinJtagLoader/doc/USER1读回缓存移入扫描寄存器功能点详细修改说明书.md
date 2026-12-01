# USER1 读回缓存移入扫描寄存器功能点详细修改说明书

## 目标

移除同步系统路径中 RAM controller 的 32 位 `o_read_data` 缓存。在下一次被接受的 USER1 Capture/Shift 沿，先把 SERV RAM 当前地址的输出采入现有扫描移位寄存器，再启动 word 地址递增。RAM 输出保持原有自由运行方式，不新增输出保持逻辑。

## 根因与设计现状

- SERV BSRAM 在系统时钟沿把当前 RAM 地址的数据送到 `i_wb_rdt`；即使 Wishbone CYC 空闲，RAM 输出也会随地址变化而更新。
- RAM controller 原本在读 ACK 时把 `i_wb_rdt` 缓存进 32 位 `o_read_data`，并立即递增 word 地址。
- 删除缓存后，若仍在 ACK 时递增，RAM 自由运行输出会在下一次 USER1 Capture 前切换到下一个 word，导致读回错字。
- 通用 TCK 域 IP 仍需默认缓存；只对系统同步采样 IP 关闭缓存并延迟地址递增。

## 修改方案

1. 给 RAM controller 增加参数 `BUFFER_READ_DATA`（默认 1）和 `DEFER_READ_ADDRESS_INCREMENT`（默认 0），保留通用 IP 的默认行为。
2. `BUFFER_READ_DATA=0` 时，`o_read_data` 为 `i_wb_rdt` 组合旁路，不综合 32 位缓存寄存器。
3. 同步系统 IP 使用无缓存和延迟递增模式。读 ACK 只设置一位 `read_address_increment_pending`，不递增 `word_address`。
4. 下一次被接受的 USER1 Capture/Shift 沿，将当前 `i_wb_rdt` 装入已有 `scan_shift_user1`，并在同一系统时钟沿消费 pending、启动 word 地址递增。随后 RAM 输出按原设计自由更新到新地址。
5. 若 Capture 因 `token_busy` 被丢弃，不消费 pending；下一次被接受的 Capture 再采当前地址数据并递增。
6. 写 ACK 继续立即递增；SET_ADDR 清除 pending。地址范围、READ_DATA_END、ERR 和忙时丢新帧语义保持不变。

## 验收标准

- RAM controller 默认缓存模式和 12/16 位 word address 定向测试通过。
- USER2 扫描宽度 8/33 的同步 USER1 仿真通过，覆盖 token 对齐、连续读回、Capture 后递增及忙时丢新帧。
- Gowin 27 MHz P&R 成功，且不恢复 32 位输出缓存、不增加 BSRAM。
- 仿真和 P&R 不等同于板级验证；上板须单独执行。

## 当前验证结果（2026-12-01）

- USER2 宽度 8 和 33 同步仿真均通过；READ ACK 后地址保持当前 word，下一次有效 Capture 采样后才推进，连续读回正确。
- Token 对齐问题不由 RAM 缓存移除导致：优化前 RTL/bench 的 A/B 结果是 `last_sample_pending` 滞留、mailbox 未提交；Update-DR 收尾接受 pending 帧后，未门控的收尾上升沿移位才被显现。详见 [`USER1 Capture-Shift边界预推进修正功能点详细修改说明书.md`](USER1%20Capture-Shift边界预推进修正功能点详细修改说明书.md)。
- Gowin 27 MHz P&R 通过。层级报告：RAM controller 22 FF/57 LUT，jtag_loader 100 FF/135 LUT；整机 358 FF、741 LUT、38 ALU、9/10 BSRAM。相对功能优化前基线 389 FF/736 LUT，减少 31 FF、增加 5 LUT。
- 位流 SHA-256：`C9DF0D3B3ABCEC66B1261066F330A0B3597A7BE01F7C9349CC2AC736F012B20F`。最终位流尚未上板验证。
