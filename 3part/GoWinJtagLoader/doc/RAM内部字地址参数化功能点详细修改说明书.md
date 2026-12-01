# RAM 内部字地址参数化功能点详细修改说明书

## 目标

RAM 控制器内部按 32-bit word 编址，避免以 byte-address 保存 24 位并串行执行 `+4`。成功读写后内部 word address 加 1；Wishbone-like 端口仍输出 byte address。

## 参数与地址语义

- 参数名：`WORD_ADDR_WIDTH`，默认 16 位。有效范围为 1..22 位，因为 USER1 `SET_ADDR` 仍是 24-bit byte address，右移 2 位后最多 22-bit word address。
- `MEM_BYTES` 仍以 byte 为单位，最大 16 MiB；主机协议、`SET_ADDR` 字段和外部 `o_wb_adr[31:0]` 不变。
- 输入 `SET_ADDR` 必须 4-byte 对齐、低于 `MEM_BYTES`，且换算后的 word address 可由 `WORD_ADDR_WIDTH` 表示。非法地址不得产生 RAM 请求，并置现有 sticky `ADDRESS_ERROR`。
- 输出地址为零扩展后的 `{word_address, 2'b00}`；每次 ACK 的读或写后 `word_address += 1`。ERR 不推进地址。到达配置地址宽度的最大值后必须标记地址无效，禁止回绕后访问低地址。
- 移除逐位串行加法器及其活动/位号/进位状态；ACK 后地址在一个系统时钟沿完成递增。下一 token 到达时仍按 `MEM_BYTES` 和地址有效状态检查。

## 修改范围

- `servant/jtag_user1_word_loader_ram.v`：新增参数、内部 word address、SET_ADDR 可表示性检查、byte address 输出转换、ACK 后加一及回绕保护。
- `servant/jtag_user1_word_loader_sync_ip.v` 与 `servant/jtag_user1_word_loader_ip.v`：传递参数（同步实现与通用 IP 均维持一致的配置入口）。
- Tang Nano 顶层与 Gowin wrapper：默认透传 16 位 word address。
- RAM 控制器 testbench：覆盖 0、`0x3FFC`、未对齐、超 MEM_BYTES、参数位宽不足、ACK/ERR 递增规则。

## 验收

1. 现有 RAM 写读、continuation、地址错误与总线错误定向仿真通过。
2. 16 KiB 配置下 `0x3FFC` 是最后合法 word；ACK 后下一访问被范围检查拒绝且不访问地址 0。
3. 以较窄 WORD_ADDR_WIDTH 配合较大 MEM_BYTES，超出表示范围的 SET_ADDR 被拒绝。
4. Gowin 综合层级报告确认地址/加法控制 FF 与 LUT 有下降；记录优化前后数字。P&R 警告与实板状态另行报告，不把仿真通过等同于板级通过。

## 不在本项范围

不更改 USER1 token/mailbox 生命周期、USER2 扫描宽度、主机 byte-address 协议或 Wishbone-like 握手定义。

## 实施结果

- `WORD_ADDR_WIDTH` 已加入 RAM controller、同步/通用 IP、Gowin wrapper 和板级顶层；默认 16，板级构建脚本可配置 1..22。
- 地址采用 word-address +1，外部仍输出 byte address；串行逐位 `+4` 状态已移除。
- `WORD_ADDR_WIDTH=12` 与默认 16 的 RAM 定向仿真通过，包含 `0x3FFC` 末地址、ACK 后越界、连续写入、读回和未对齐地址。
- RAM controller 综合资源从 101 LUT/68 FF 降至 46 LUT/53 FF。
