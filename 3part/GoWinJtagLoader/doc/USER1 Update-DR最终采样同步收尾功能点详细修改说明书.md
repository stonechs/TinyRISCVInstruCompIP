# USER1 Update-DR 最终采样同步收尾功能点详细修改说明书

## 目标

修正系统时钟采样路径中 USER1 Shift-DR 收尾与 Update-DR 同步信号接近时，扫描状态已返回 IDLE、但 `last_sample_pending` 仍未清零的问题；确保 Update 收到时对最后一位 TDI 做一致处理。

## 现状与问题

- USER1 的 TCK、TDI、Capture/Shift 和 Update 信号分别同步到系统时钟域。
- 最后一个 Shift TCK 上升沿后，Capture/Shift qualifier 撤销；系统时钟逻辑置位 `last_sample_pending`，等待下一次 TCK 下降事件接收最后一位 TDI。
- 如果 Update-DR 的同步事件先于该下降事件被系统时钟逻辑观察到，现有 Update 分支会直接转到 `SCAN_IDLE`，但不会消费 `last_sample_pending`，因此标记会滞留且最后一位未合入扫描 token。

## 修改方案

1. 增加 `doc/USER1 Update-DR最终采样同步收尾功能点详细修改说明书.md` 后再修改 RTL。
2. Update-DR 到达时，若状态为 `SCAN_COMPLETE`，保持现有提交行为。
3. 若状态为 `SCAN_SHIFT` 且 `last_sample_pending` 为 1，则用已稳定的 `tdi_sync_sys` 写入 `scan_shift_user1[32]`，随后提交该完整 token。
4. 对 Update-DR 收尾路径显式清除 `last_sample_pending`，并进入 `SCAN_IDLE`。
5. 不改 USER1 token 格式、RAM 请求/ACK 时序、忙时丢帧策略或 TCK 域通用 IP。

## 验收标准

- Verilator 系统同步 USER1 仿真在 USER2 扫描宽度 8 和 33 下通过。
- 读回连续字、忙时丢帧、ERR/范围检查等既有场景保持通过。
- Gowin 综合/P&R 不新增显著资源；板级验证需等同步仿真通过后执行。

