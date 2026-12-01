# Tang Nano 4K JTAG 系统时钟采样方案

状态（2026-11-30）：USER1/USER2、RAM 双字写入与逐字回读已在 Tang Nano 4K 实板通过；系统时钟 27 MHz，TCK 2.5 MHz。TCK 跨域时序约束仍需单独处理。

## 采样原则

USER1 扫描逻辑仍以 `i_sys_clk` 为唯一时钟。系统域持续同步 GW_JTAG 的 TCK、TDI、Capture/Shift、Update 和 USER1，并检测同步后的 TCK **上升、下降事件**；TCK 不作为 USER1 的 HDL 时钟，也不经过 LUT 延迟链。这里要区分三个时序层次：主机在物理 TCK 边沿驱动 TMS/TDI 并采样 TDO；GW_JTAG 原语在接收 TCK 后更新其送给用户逻辑的 `tck_o`、`tdi_o` 和 TAP 状态输出；USER1 再将这些用户侧输出经两级 `sys_clk` 同步后，才在系统域识别上升/下降事件并处理。因而表中的 Tn↑/Tn↓是主机/原语侧的物理 TCK 时刻，系统域动作发生在同步传播后的 `sys_clk` 周期，不能把两者视作同一边沿。TDI 在用户侧输出稳定并经过同步后，于系统域检测到的下降事件处理；TDO 则由系统域预装和推进，必须赶在原语对应下降沿取样前稳定。同步器仍须保留。

GW_JTAG 只输出一根合并的 `shift_dr_capture_dr_o`，不能仅凭其当前为高区分 Capture 和 Shift。实板变长扫描证实：系统域同步后首次识别到 Capture/Shift 有效时，必须及时把待发送数据预装入扫描寄存器，并确保首位 TDO 在原语对应下降沿前稳定；若把首次有效事件仅当作 Capture 标记、再等下一事件才开始装载/处理，会吞掉 D0，33 位扫描只计入 31 位并拒绝 Update。TDO 若晚过原语取样下降沿才准备好，会造成回读整体偏移。当前设计通过同步后的合并信号电平在 `sys_clk` 域预装数据；同步检测到 TCK 上升事件后推进 TDO；下降事件到来时，若仍在首个 `SCAN_IDLE`，只切换到 `SCAN_SHIFT` 并清零计数，不接收 TDI。后续下降事件才把 TDI 写入 bit32；即使 Shift 信号已变低，末位仍补收。USER1 的 TDI/TDO 共用一个 33 位寄存器。

## 一帧 USER1 扫描

每个 token 是独立的 33-bit DR scan，LSB-first；输入 `bit[32]` 是控制/数据标志，`bit[31:0]` 是 payload。读回装入 `{1'b0, read_data}`，从 TDO 依次输出 D0–D32，其中 D32 当前为 0。主机对 RAM word 使用 D0–D31。

| 主机/原语侧 TCK 时刻 | TAP 与 GW_JTAG 用户侧输出 | 系统域动作（经两级同步后） |
| --- | --- | --- |
| T2↑ 后、T2↓ 前 | TAP 进入 Capture-DR；GW_JTAG 用户侧合并 Capture/Shift 信号有效 | 仍处于 `SCAN_IDLE`；同步后的合并信号有效时立即预装待读回字，TDO D0 在 T2↓ 前稳定。预装不以 TCK 下降事件为触发条件 |
| T2↓ | GW_JTAG 取得当前用户 TDO 首位 D0 | 系统域检测到对应下降事件时，`SCAN_IDLE` 转入 `SCAN_SHIFT` 并清零计数；此事件不采 TDI |
| T3↑ | 主机采 TDO D0；TAP 进入 Shift-DR，GW_JTAG 随后更新用户侧 TDI D0 | 对应上升事件同步到系统域后，共用寄存器右移，D1 到达 bit0 |
| T3↓ | GW_JTAG 取得下一位 TDO D1 | TDI D0 经同步稳定后，在系统域对应下降事件写入共用寄存器 bit32，不再右移 |
| 后续扫描事件 | Shift-DR 持续；每个物理 TCK 边沿后 GW_JTAG 更新用户侧输出 | 两级同步后，上升事件推进 TDO；下降事件写入 TDI bit32 并计数 |
| Tn↑（最后扫描上升沿） | 主机采 TDO D32；TMS=1 使 TAP 随后进入 Exit1-DR；高云给出最后的 TDI D32 | — |
| Tn↓（主机/原语侧） | 合并 Capture/Shift 已变低 | 同步后依据 `scan_phase==SCAN_SHIFT` 且计数为 32 接收最后的 TDI D32，置为 `SCAN_COMPLETE`；TDO 此后不用 |
| Tn+1↑ / Tn+1↓（主机/原语侧） | TAP 进入 Update-DR，Update 用户侧输出随后有效 | Update 经同步后，在系统域下降事件确认；完整 token 只提交邮箱一次 |

TDO 首位须在 GW_JTAG 原语的 T2↓ 取样前装入并稳定；每次同步识别的上升事件后右移一次，下降事件只写 bit32。因此输出位序和输入 token 可在同一个寄存器中完成。下降沿截止时间来自 GW_JTAG 原语接口和实板对齐结果；系统域动作还经过同步器，不能把主机边沿、原语用户侧输出变化和 `sys_clk` 处理边沿混成一个时刻，也不能把“用户侧信号已变化”误当成还多出一个完整 TCK 周期。四张早期 SVG 草图采用过时的上升事件方案，保留在 `doc/` 供追溯，不作为当前实现的验收依据。

## 写入 RAM

PC 按顺序发送 `SET_ADDR(address)`、`WRITE`，再发送一个或多个数据 token。每个 token 都走上面完整的 Capture、33 位 Shift 和 Update 流程。

| token | Update 后的系统侧动作 |
| --- | --- |
| `SET_ADDR` | 设置 24-bit byte address |
| `WRITE` | 进入写模式 |
| 数据 token（`bit32=0`） | 发出 Wishbone 单字写，等待 ACK；成功后地址加 4 |

主机按既定流程连续发送，不增加逐字等待命令。邮箱忙而无法接收时，按既定规则置溢出状态，不得覆盖未处理 token。

## 读取 RAM

读取序列为：`SET_ADDR(start)` → `READ` → `N−1` 个 continuation → `READ_DATA_END`。

| 阶段 | 系统侧动作 | TDO |
| --- | --- | --- |
| `READ` 的 Update | 启动首个 Wishbone read；ACK 后锁存 word 0 | 此帧忽略 |
| continuation 的 Capture/Shift | Capture 装入已锁存的 word；Shift 时继续移入输入 token，同时移出该 word | 主机采样 32-bit word，LSB-first |
| continuation 的 Update | 启动下一个 word 的 read；ACK 后锁存结果，地址加 4 | 本帧返回前一笔已准备好的 word |
| `READ_DATA_END` 的 Capture/Shift | Capture 装入最后一个已锁存 word；Shift 移出它 | 主机采样最后一个 word |
| `READ_DATA_END` 的 Update | 清除 READ mode，不再启动下一笔 read | — |

N 个 word 的结果是：`N−1` 个 continuation 加 1 个 END scan，共回读 N 个 word；N=1 时只需 END scan 回读 word 0。READ 和 continuation 的 RAM 结果必须在后续扫描 Capture 前准备好，不定义额外 dummy token。

## 当前实现与验收

当前 `jtag_user1_word_loader_sync_ip.v` 在系统域处理 USER1 的 TDI/TDO、token 和 Wishbone；USER1 输入输出复用一个 33 位扫描寄存器。USER2 仍在 TCK 域移位，首位通过组合旁路在首个高电平后的下降沿前提供，避免 PC 读回整体左移一位。

实板验收（末位标记版）：USER2 回传状态但不再回传扫描计数；正常 HOLD/WRITE/READ/END 状态均通过，初始化 RAM 两字 `0x40000537`、`0x00050513` 曾通过此前版本验收。末位标记版对五种完整 16 KiB 模式逐字写入和读回全部匹配，最高地址 `0x3FFC` 读回正确。资源、日志和剩余 STA 警告见 `project_status.md`。

## 验收

- 每帧恰好移入 33 位；结束 Shift 的事件不多移一位。
- PC 发送的 token 与系统邮箱收到的 token 完全相同。
- 两个相邻 RAM word 写入后，经 continuation 和 END 逐字读回一致。
