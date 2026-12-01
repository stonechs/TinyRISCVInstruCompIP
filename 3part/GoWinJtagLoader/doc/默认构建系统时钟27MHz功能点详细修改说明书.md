# 默认构建系统时钟 27 MHz 功能点详细修改说明书

## 目标

让项目所有无显式时钟参数的 Tang Nano 4K FPGA 构建默认输出 `sys_clk=27 MHz`，与近期完成板级功能验证的配置一致。

## 修改范围

1. Gowin 构建脚本 `script/build_tangnano4k_jtag_word_loader.ps1` 的 `SysClockMHz` 默认值改为 27 MHz。
2. 直接 FuseSoC Tang Nano 4K 顶层 `servant/servant_tangnano4k.v` 的 PLL 默认配置改为 27 MHz。
3. 可复用 loader 顶层 `servant/servant_tangnano4k_word_loader.v` 的 PLL 默认配置改为 27 MHz。
4. 基础 SDC `data/tangnano4k.sdc` 的 PLL generated clock 倍频改为 1，使约束与 27 MHz PLL 输出一致。
5. Gowin 构建脚本继续接受 `-SysClockMHz 54`；根据源文件当前 PLL/SDC 配置，在 27 MHz 与 54 MHz 之间正确切换。若源配置既不符合 27 MHz 也不符合 54 MHz，构建应报错，避免输出频率和约束不一致。
6. README 更新默认值说明，注明 54 MHz 仅由显式参数启用。

## 不在范围内

- 不改历史实验记录中的 54 MHz 数据和结论。
- 不改 JTAG TCK 频率；该约束由独立的 `JtagTckMHz` 参数控制。
- 不改 PLL 结构、SERV 参数、RTL 行为或时序例外。
- 不下载新位流到板卡，不写 Flash。

## 验收标准

1. 先写本说明，再修改源文件。
2. 构建脚本参数解析和默认值检查通过。
3. 默认构建生成的 PLL 为 27 MHz，SDC 中 `sys_clk` 为 27 MHz；P&R 成功。
4. 显式 `-SysClockMHz 54` 的脚本变换逻辑仍正确，生成 PLL 与 SDC 均为 54 MHz。
5. 项目状态页更新构建默认频率；构建不等于板级或 STA 验证。
