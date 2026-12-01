# USER1 最后下降事件完成判定功能点详细修改说明书

## 问题定位

当前 bench 在最后有效 TCK 上升沿发送第 33 位后才进入 Exit1→Update，Update 没有提前发。失败逐拍记录中，最后有效下降事件到达时 `scan_phase=SCAN_SHIFT`、`capture_shift_sync_sys=0`、`last_sample_pending=0`。RTL 仅在旧的 `last_sample_pending=1` 时接收末位并进入 `SCAN_COMPLETE`，而同一系统时钟沿对 pending 的赋值不能立即供状态机使用。因此该下降事件被忽略，本地状态滞留在 SHIFT，随后 Update 边界上升事件被错误当作移位。

## 修正规则

1. 不以 `update_sync_sys` 或 Capture/Shift qualifier 门控 TCK 上升事件；恢复 `tck_rise_sys && scan_phase==SCAN_SHIFT && user1_sync_sys` 原移位条件。
2. 在 `tck_fall_sys` 且 `scan_phase==SCAN_SHIFT` 时，若旧的 pending 已置位，或 `capture_shift_sync_sys` 已撤销，就在该下降事件接收最终 TDI 并转入 `SCAN_COMPLETE`。不能等待下一次 TCK 下降事件。
3. Update 分支只提交 `SCAN_COMPLETE` 帧，不在 `SCAN_SHIFT` 状态补收最终位；这样任何过早 Update 都会暴露为未提交，避免用 Update 条件掩盖时序错误。
4. 保持 RAM Capture 后递增、USER2 路径和忙时丢新帧语义。

## 验证

- USER2 8/33 位，qualifier 在最后上升沿后立即撤销和随后下降沿撤销的两种仿真时序均正确接收 `0x104000000` 并通过读回。
- 延迟撤销 qualifier 的边界用例单独报告，不假设已支持。
- 27 MHz Gowin P&R 与实板 SRAM/USER1/16 KiB 读回结果分别报告。

## 验证结果（2026-12-01）

- 用户指出不能用同步 Update 作为移位门控后，已从 RTL 撤除该条件。逐拍记录显示最后一个有效下降事件处于 `SCAN_SHIFT`、qualifier=0、旧 pending=0；旧实现同拍置 pending 却必须等下一个下降事件才消费，这是本地状态滞留的直接根因。现在该下降事件直接收取最终 TDI 并进入 `SCAN_COMPLETE`，Update 只提交完成帧。
- USER2 宽度 8/33 的 `deassert_mode=0/1` 完整同步仿真均 PASS；`deassert_mode=2` 首帧失败，`0x104000000` 扫成 `0x082000000`。该延迟 qualifier 时序与 GW_JTAG 实际输出的对应关系尚未验证。
- Gowin 默认 27 MHz P&R 成功：整机 358 FF、727 LUT、38 ALU、9/10 BSRAM；jtag_loader 层级 100 FF、133 LUT。位流 SHA-256 `C998741B76DA8F6C9B51C674FB84C46973FE8B2BB06657C0673F81EEE373232B`。
- 该最终位流 Tang Nano 4K 实板 SRAM Program/Verify、8 word 边界冒烟与恢复、16 KiB/4096 word 逐字读回均通过；日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-130238.log`。只写配置 SRAM 和 SERV RAM，未写 Flash。
- 待确认：若真实 GW_JTAG 同步 Update 在最后一个有效下降事件前变高，当前 Update 分支优先退出，不会提交未完成帧。需要实际 GW_JTAG qualifier/Update 波形或覆盖这一顺序的接口模型确认。

## 2026-12-01 mode 2 适用范围更正

用户确认：qualifier 保持到 Exit1-DR→Update-DR 上升沿之后才撤销在真实 GW_JTAG 接口时序中不可能发生。因此 mode 2 仅是人为无效输入的负向测试，不作为本功能的支持目标；前文关于等待真实波形确认 mode 2 是否可能的描述已撤销。不得为了该用例修改 USER1 移位条件。
