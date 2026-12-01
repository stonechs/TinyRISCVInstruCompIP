# USER1 末位 pending 标志移除功能点详细修改说明书

## 依据

当前 USER1 扫描状态机只在系统域检测到的 TCK 下降事件接收 TDI。`SCAN_SHIFT` 中一旦 `capture_shift_sync_sys=0`，该下降事件直接接收末位并转入 `SCAN_COMPLETE`。因此 `last_sample_pending` 不再是独立状态：原置位条件只是 `SCAN_SHIFT && !capture_shift_sync_sys && !update_sync_sys`，而完成条件已直接检查 `!capture_shift_sync_sys`。保留 pending 会重复描述同一边界，并可能让旧值影响下一次事件。

## 修改

1. 删除 `last_sample_pending` 寄存器、置位/清零逻辑及 testbench 对内部寄存器的引用。
2. `SCAN_SHIFT` 在第一个 `tck_fall_sys && !capture_shift_sync_sys` 接收最后 TDI、转 `SCAN_COMPLETE`；qualifier 有效时正常接收中间位。
3. TCK 上升移位条件保持 `tck_rise_sys && scan_phase==SCAN_SHIFT && user1_sync_sys`，不加 `!update_sync_sys` 或 Capture/Shift qualifier 门控。
4. Update 仍只提交 `SCAN_COMPLETE` 帧。`update_sync_sys` 只用于区分 Update 分支，不作为 Shift 内部完成条件。
5. bench 仍检验扫描结束回到 `SCAN_IDLE`、收到原样 token、连续读回及忙时丢帧。

## 验证

- USER2 8/33，qualifier 默认/最后上升沿后立即撤销两种仿真时序通过。
- 27 MHz Gowin P&R，比较 USER1 loader FF/LUT。
- 最终位流实板 SRAM Verify、USER1 冒烟和 16 KiB 逐字读回；只写 FPGA SRAM 与 SERV RAM，不写 Flash。
- qualifier 延迟撤销模式单独报告，不与有效时序混为一谈。

## 2026-12-01 验证结果

- 源码和 bench 不再引用 `last_sample_pending`。USER1 TCK 上升移位条件保持原式；Update 只提交 `SCAN_COMPLETE`。`SCAN_SHIFT` 在第一个 qualifier 已撤销的 TCK 下降事件直接收取最终位。
- Verilator：USER2 8/33 位的 `deassert_mode=0/1` 均 PASS；`deassert_mode=2` 均在首帧失败，收到 `0x082000000`，该延迟 qualifier 时序是否对应真实 GW_JTAG 输出尚未确认。
- Gowin 默认 27 MHz P&R 成功：loader 99 FF/129 LUT，整机 357 FF/749 LUT/9 BSRAM。相对此前保留 pending 的最终构建，loader 和整机各减少 1 FF；LUT 按本次综合/布局报告记录，不把布局差异归因于这一位寄存器。
- 位流 `build/no_pending_final27/tangnano4k/impl/pnr/project.fs`，SHA-256 `DB79E0D1BA0B227DE5C0900C25E0C9F043D77F4EEDC6F3726BB1EA37A660912A`。Tang Nano 4K 实板 SRAM Program/Verify、8 word 冒烟与恢复、16 KiB/4096 word 逐字读回均 PASS。日志 `build/jtag_word_loader_cli_logs/board-{program,smoke,load}-20261201-135215.log`。未写 Flash。

## Update 与 SCAN_SHIFT 重叠逐拍验证计划（2026-12-01）

用户要求确认修改后仿真中是否还出现 `update_sync_sys=1` 且 `scan_phase==SCAN_SHIFT`。在同步 bench 的每个 `sys_clk` 上升沿对这两个当前寄存器值直接断言；若重叠，打印时间、TCK 检测边沿、qualifier、状态并终止仿真。使用现有 USER2 8/33 和 qualifier 默认/提前撤销用例复跑。此断言属于验证仪表，不改变 DUT 或 TAP 刺激。

## Update/SCAN_SHIFT 逐拍断言结果（2026-12-01）

- bench 在每个 `sys_clk` 上升沿直接检查 `dut.update_sync_sys && dut.scan_phase==SCAN_SHIFT`，一旦同时为真立即 `$fatal` 并打印时刻、TCK 检测边沿和同步 qualifier。
- USER2 8/33 × qualifier 默认撤销 `deassert_mode=0`、最后有效上升沿后立即撤销 `deassert_mode=1`，共四组完整仿真均 PASS；未触发该断言。
- qualifier 延迟到 Exit1→Update 上升沿后才撤销的 `deassert_mode=2`，USER2 8/33 均在 t=14.643 μs 触发断言：`tck_rise_sys=1`、`tck_fall_sys=0`、`capture_shift_sync_sys=0`、`update_sync_sys=1`、`scan_phase=SCAN_SHIFT`。这是 bench 注入的迟撤销输入序列；真实 GW_JTAG 是否可能给出相同序列仍需实际信号时序证据。
- 断言为纯 bench 修改，不进入 RTL 综合；本次未改变已完成 P&R/实板验证的 DUT。

## 2026-12-01 mode 2 用例定位更正

用户确认：`shift_dr_capture_dr_o` 不会保持到 Exit1-DR→Update-DR 上升沿之后才撤销。`deassert_mode=2` 是人为违反此接口时序的故障注入，不是需要通过的功能用例，也不作为真实硬件待支持的时序边界。前文关于“真实 GW_JTAG 是否会给出 mode 2 时序、待测量”的表述在此撤销。先前为使 mode 2 通过而尝试的 `!update_sync_sys`/qualifier 移位门控均已撤销。有效时序按 mode 0/1 的四组仿真，以及最终位流实板 SRAM Verify、USER1 冒烟和 16 KiB 读回验收。
