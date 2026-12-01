# USER2 扫描宽度参数化功能点详细修改说明书

## 目标

将系统时钟采样实现中的 USER2 TCK 域移位寄存器从固定 33 位改为参数化宽度，普通状态读取默认只保留 8 位，以减少 FF 和移位选择逻辑。

## 接口与参数

- 参数名：`USER2_SCAN_WIDTH`。
- 默认值：8；最小值：8；最大值：33（当前 USER2 trace 是 33 位）。
- 参数从 Tang Nano 顶层经 Gowin JTAG wrapper 传递到 `jtag_user1_word_loader_sync_ip`；通用 IP 示例保持默认配置。
- `DEBUG_TRACE=0` 时，USER2 输出低 8 位状态；超过 8 位的配置位以零扩展方式移位。
- `DEBUG_TRACE=1` 时必须设置 `USER2_SCAN_WIDTH=33`，USER2 返回现有 33 位 trace；非法参数组合需在仿真/综合前报错或由明确的 elaboration guard 拒绝。

## 行为约束

- 8 位默认模式的 Capture 首位、bit0-first 移位、USER2 选择和 TDO 时序保持不变。
- 状态同步器仍为两级 8 位，不随扫描移位宽度缩放。
- 参数化只缩小 USER2 扫描移位寄存器，不改变 USER1 固定 33 位协议或状态字格式。

## 修改范围

- `servant/jtag_user1_word_loader_sync_ip.v`：新增参数，参数化 USER2 扫描寄存器和 Capture/Shift 数据切片。
- `servant/gw_jtag_user1_word_loader.v`、`servant/servant_tangnano4k_word_loader.v`：透传参数，板级默认 8 位。
- `bench/jtag_user1_word_loader_sync_tb.v`：既有 33 位 trace 仿真显式设置 33；另增加默认 8 位扫描检查。
- 板级构建脚本若暴露参数，默认 8、有效范围 8..33；不改变现有 CLI 协议。

## 验收

1. 默认参数 Verilator lint/elaboration 通过，8-bit USER2 返回 status 字节正确。
2. `USER2_SCAN_WIDTH=33, DEBUG_TRACE=1` 的原 trace 回归仍通过。
3. 最小合法宽度 8 与最大支持宽度 33 均可 elaboration；7 和 `DEBUG_TRACE=1` 配 8 位应拒绝或由固定规则禁止。
4. Gowin 层级资源报告确认 USER2 扫描 FF 从 33 降为 8（净少 25 FF 的结构目标）；实际总资源以综合报告为准。

## 不在本项范围

不改变 USER1 mailbox、RAM 地址表示、Wishbone 时序或 USER2 状态跨域同步器。

## 实施结果

- 已在同步 IP、Gowin wrapper 和 Tang Nano 顶层增加宽度参数，默认 8；同步定向测试台支持 `-User2ScanWidth 8|33`。
- 8 位状态和 33 位 trace 两种配置定向 Verilator 仿真均通过。
- Gowin 综合确认前端由 100 LUT/135 FF 降至 78 LUT/78 FF；该差值还包含其余同步前端变化，不能全部归因于 USER2 位宽单项。
