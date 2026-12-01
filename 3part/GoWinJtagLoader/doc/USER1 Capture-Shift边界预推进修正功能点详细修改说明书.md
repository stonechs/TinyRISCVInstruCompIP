# USER1 Capture-Shift 移位边界门控功能点详细修改说明书

## 目标

修正同步采样 USER1 路径在 Shift 收尾边界误推进移位寄存器的问题。该边界问题在加入 Update-DR pending 收尾提交后被当前仿真用例暴露；不能归因于 RAM 读缓存移除。

## 根因

- USER1 扫描期间，`capture_shift_sync_sys` 表示当前仍在 Capture/Shift 阶段；`update_sync_sys` 表示 Update-DR 已到达。
- 优化前标签 `pre-resource-optimization-20261201` 中已有相同的未加 qualifier 门控移位条件，因此这不是 RAM 缓存或地址递增修改引入的移位行为。
- 当前仿真复现中，Shift 收尾/Exit1-DR 到 Update-DR 边界的上升事件到达时，系统域 `scan_phase` 仍为 `SCAN_SHIFT`，而 `capture_shift_sync_sys=0`、`update_sync_sys=1`。旧条件仍会推进扫描寄存器；随后 Update 收尾逻辑接受 pending 帧并写入最终 TDI，于是 payload 从 `0x104000000` 变成 `0x102000000`。
- 优化前 A/B（标签 `pre-resource-optimization-20261201` 的 RTL 与该标签自带测试 bench）在相同时序用例下并未提交错误 token，而是因 `last_sample_pending` 留在 1 而失败，日志显示 `scan_shift_user1=0x002000000`、mailbox 为 0。加入 Update-DR pending 收尾后，该帧开始被提交，边界多移一位便表现为 `0x102000000`。这说明触发提交变化的是收尾修正；RAM 缓存优化不是移位原因。此前实板版本是否经历了相同 qualifier/TCK 序列，尚无 A/B 板测证据。
- Capture/Shift 有效期间的首个上升沿是正常 TDO 推进事件，必须保留；之前提出的跳过首个上升沿不是正确修复。

## 修改方案

1. 修改 RTL 前保存本说明。
2. 系统同步 TCK 上升事件仅在 `scan_phase==SCAN_SHIFT`、USER1 有效、`capture_shift_sync_sys=1` 且 `update_sync_sys=0` 时推进移位寄存器。
3. Update-DR、退出 USER1 或 qualifier 拉低后的时钟边沿不推进移位寄存器；此修正属于 USER1 Shift 收尾边界，不改变 RAM 读地址或输出行为。
4. TDI 下降事件采样、最终位处理、RAM/ACK 时序、token 格式和忙时丢新帧语义保持不变。

## 验收标准

- Verilator 同步 USER1 测试中，33 位 HOLD token 从 `0x104000000` 原样接收。
- USER2 扫描宽度 8 和 33 均通过，并继续通过连续 RAM 读回、忙时丢帧和地址检查场景。
- 27 MHz Gowin P&R 通过；该修改不新增状态寄存器。
- 同步仿真通过前不对该位流做板级 RAM 写入验证。


## 2026-12-01 修订：最后有效上升沿可早于同步后的 Capture/Shift qualifier

本说明第 2 条原门控方案中要求 `capture_shift_sync_sys=1`，已被 `deassert_mode=1` 反例推翻：主机最后一位使用 TMS=1 的 TCK 上升沿发送，qualifier 可在该沿后立即撤销；系统域看到同步 TCK 上升事件时 qualifier 已为 0，原门控会漏掉必要右移，`0x104000000` 变成 `0x108000000`。Update 在最后一位之后才发，测试脚本没有早发。当前修订门控只用 `!update_sync_sys` 排除后续 Update 边界上升事件，详细说明见 `USER1最后一位Shift边界门控修正功能点详细修改说明书.md`。
