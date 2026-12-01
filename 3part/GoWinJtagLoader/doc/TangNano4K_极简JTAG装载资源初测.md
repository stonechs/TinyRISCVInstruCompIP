# Tang Nano 4K 极简 JTAG 装载逻辑资源初测

- 日期：2026-11-28
- RTL 基线：v0.0.40，阶段 3 USER1 原始读回
- 工具：Gowin EDA Education V1.9.11.03；器件 `GW1NSR-LV4CQN48PC6/I5`（GW1NSR-4C）
- 顶层：`servant_tangnano4k_word_loader`
- 结果类型：Gowin 综合、布局布线与位流生成完成；未下载到板卡。

## JTAG 装载相关逻辑

按综合层级资源 XML 将扫描 PHY/控制器、Wishbone word-loader 和 CPU/loader 共用 RAM 的选择逻辑计入装载通路：

| 层级 | LUT | FF | ALU | 计入内容 |
| --- | ---: | ---: | ---: | --- |
| `jtag_loader` | 61 | 130 | 0 | USER1/USER2 扫描控制器 53 LUT，以及 TCK 延迟链 8 LUT |
| `loader_ram` | 103 | 92 | 4 | token/地址控制、24-bit 串行 `+4`、Wishbone 读写和范围检查 |
| `system` 顶层直连逻辑 | 57 | 0 | 0 | CPU/loader 的 RAM 端口选择和访问隔离，归入装载所需开销 |
| **JTAG 装载通路合计** | **221** | **222** | **4** | 不含 SERV CPU、RAM 本体及 `GW_JTAG` PHY |

其中，USER1/USER2 控制器本身是 53 LUT、130 FF；TCK 延迟链是 8 LUT。外接 RAM 控制器和串行地址逻辑为 103 LUT、92 FF、4 ALU。为使 loader 独占 RAM 并挂起 CPU，系统的 RAM 端口 mux 另用 57 LUT。

需求定义的装载逻辑上限为 200 LUT4，当前按完整 RAM 接入路径统计为 **221 LUT4，超过目标 21 LUT4**。如果只看 USER 接收器、状态逻辑、RAM 控制器和延迟链而不计 CPU/loader 共用 RAM 的选择逻辑，则为 164 LUT；但这个数字漏掉了实际连接 RAM 必需的 57 LUT，不宜作为完整装载开销。

`GW_JTAG` 由 Gowin 提供的 `gw_jtag.v` 映射为器件 JTAG 专用 PHY。Gowin 的层级 LUT/FF 统计没有给它单列 LUT/FF 数字；它不包含在上表装载 LUT 合计中。生成配置仍为 `JTAGAsRegularIO: OFF`。

## 全设计资源

布局布线报告的全顶层资源：

| 资源 | 用量 |
| --- | ---: |
| LUT4 | 601 |
| ALU | 76 |
| FF | 519 |
| BSRAM | 9/10（8 SP + 1 SDPB） |

全设计数据包含单核 SERV、16 KiB 程序 RAM、RF RAM、定时器/GPIO 等外设、复位/PLL 顶层逻辑以及 JTAG 装载逻辑。不可将 601 LUT 视作 JTAG 桥单独开销。层级合计与 P&R 最终 LUT 数有 3 LUT 的映射差异：综合层级 XML 顶层汇总 604 LUT，布局布线报告为 601 LUT；分模块值取自综合层级 XML，器件全局值取自 P&R 报告。

## 复现与报告路径

普通 `.\tools\build_tangnano4k.ps1` 生成的 FuseSoC Gowin Tcl 缺少 Gowin 的 `gw_jtag.v`，首次综合因此报 `RP0008: There is no GW_JTAG resource in current device`，没有生成资源报告。用已生成工程的隔离副本补入 Gowin 安装中的 `IDE/data/ipcores/gw_jtag.v`，在 Tcl 中设置 `set_option -use_jtag_as_gpio 0` 并加入该 Verilog 文件，再运行 `make -B` 后综合、P&R 和位流生成成功。仓库 RTL 未因此修改；错误尝试与成功结果都保留在 ignored 的 `build/` 目录中。

- 生成工程：`build/serv_gw_jtag_word_loader_stage3_resource/tangnano4k/`
- 综合层级报告：`impl/gwsynthesis/project_syn_rsc.xml`
- P&R 资源报告：`impl/pnr/project.rpt.txt`
- Gowin 综合控制台日志：`build_resource.log`
- P&R 信息：TCK 和延迟 TCK 被识别为时钟，但报告 `TA1132` 未创建时钟约束。因此构建成功不等于 TCK 时序签核；本次不报告 JTAG 时序结论。

## 结论

当前阶段三 JTAG 装载路径实测为 **221 LUT4**（含 RAM 访问 mux），接近但高于 200 LUT 目标；主要项为 loader RAM/Wishbone 控制 103 LUT 和系统 RAM 选择逻辑 57 LUT。用户接口和扫描控制器为 53 LUT，TCK 延迟链为 8 LUT。阶段 7 的面积优化尚未进行。
