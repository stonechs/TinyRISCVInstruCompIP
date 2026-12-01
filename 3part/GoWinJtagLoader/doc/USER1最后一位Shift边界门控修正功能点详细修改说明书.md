# USER1 最后一位 Shift 边界门控修正功能点详细修改说明书

## 目标

允许发送第 33 位 TDI 的最后一个有效 TCK 上升沿推进扫描寄存器，同时阻止随后 Exit1-DR 到 Update-DR 的额外 TCK 上升沿推进。兼容 Capture/Shift qualifier 在最后有效上升沿后立即撤销或延至下降沿撤销。

## 实际问题

- 主机 `encode_scan()` 使用 `0x6B` 在 TMS=1 的最后一个移位时钟送第 33 位，然后才发送 Exit1-DR→Update-DR→Idle 时钟。Update 没有早发。
- 当前 RTL 在系统域检测到的 TCK 上升事件上还要求 `capture_shift_sync_sys=1`。仿真 bench 设置 `deassert_mode=1`，在最后有效上升沿后 1 ns 撤销 qualifier；同步后的 qualifier 可先于同步 TCK 上升事件变为 0，于是最后一个必要的右移被跳过，`0x104000000` 被收成 `0x108000000`。USER2 宽度 8/33 都复现。
- 默认 `deassert_mode=0` 在最后有效上升沿之后的下降沿才撤销 qualifier，当前门控碰巧通过；它不能证明更早撤销时正确。
- 先前无门控条件在随后 Update 边界的上升事件多移一位，`0x104000000` 被收成 `0x102000000`。

## 修改规则

1. USER1 扫描寄存器在 `tck_rise_sys && scan_phase==SCAN_SHIFT && user1_sync_sys && !update_sync_sys` 时右移；不把 `capture_shift_sync_sys` 当作最后上升沿的许可条件。
2. TDI 在系统域检测到的下降沿写入最高位及 Update-DR pending 收尾逻辑保持现有方式。
3. RAM 缓存、Capture 后地址递增、USER2 扫描路径保持现有行为。

## 验证

- Verilator USER2 宽度 8/33、`deassert_mode=0` 和 `1` 均接收原样 token、读回数据正确。
- `deassert_mode=2` 在 Exit1→Update 上升沿后 1 ns 才撤销 qualifier；USER2 8/33 的 token 显示正确，但 HOLD 未执行。没有 GW_JTAG 实际 qualifier 延时波形，暂列未解决的接口时序边界，不推断它必然无效。
- 27 MHz Gowin P&R 成功，整机 358 FF、711 LUT、9/10 BSRAM；位流 SHA-256 `29EBB7EAE7C48A27BCF2E6E71D0D381357FEED105073956B0604894FD6774D43`。
- Tang Nano 4K 实板 SRAM Program/Verify、8 word 边界冒烟、16 KiB/4096 word 逐字读回均通过；脚本只写配置 SRAM 与 SERV RAM，未写 Flash。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-125406.log`。

## 2026-12-01 修订：Update 移位门控方案已撤销

上一节的 `!update_sync_sys` 移位门控未从根因处理问题，现已从 RTL 撤销。根因是最后一个 qualifier 已撤销的 TCK 下降事件上，`last_sample_pending` 同拍新设而状态机只读旧值 0，未进入 `SCAN_COMPLETE`。修正为在该下降事件直接检查 qualifier 并完成末位，Update 仅提交完成帧。详见 `USER1最后下降事件完成判定功能点详细修改说明书.md`。最终位流 SHA-256 `C998741B76DA8F6C9B51C674FB84C46973FE8B2BB06657C0673F81EEE373232B`，27 MHz P&R 及 16 KiB 实板逐字读回通过。

## 2026-12-01 mode 2 适用范围更正

用户确认 mode 2 所模拟的 qualifier 延迟到 Exit1-DR→Update-DR 之后撤销不可能发生。此前提出为了该模式通过而加 `!update_sync_sys` 门控是错误做法，该条件已从 RTL 撤销。本说明旧方案和对 mode 2 的待确认描述只保留作历史记录，不再作为验收要求。
