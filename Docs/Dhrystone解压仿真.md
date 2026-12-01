# Dhrystone 2.1 实际代码流解压仿真

更新日期：2026-12-01

## 输入程序

- 来源：`D:\2026work\FPGASERV\build\dhrystone_rv32i_width1_compare_20261129` 下的 Dhrystone 2.1 源文件、启动汇编和 linker script。脚本只读该目录，复制输入到 CompIP 的忽略目录 `build/dhrystone_servant_compressed/source/` 后再编译。
- 编译器：xPack `riscv-none-elf-gcc 15.2.0-1`。
- 主要参数：`-std=gnu89 -DTIME -DDHRY_ITERS=20000 -O3 -ffreestanding -fno-builtin -fno-common -fno-strict-aliasing -march=rv32i_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax`，由 `-T link.ld` 选择板级链接布局。
- ELF ISA 属性：`rv32i2p1_zicsr2p0`，无 C 扩展。
- 从 ELF `.text` section 导出 2,423 字节。该 section 也包含链接到 `.text` 的只读常量；BSS 不在流中，程序启动代码负责清零。

## 编码和实际打包

编码脚本 `script/encode_delta16_stream.py` 对每条 32-bit word 搜索最近最多 16 条历史指令，选字节差异最少的引用；输出 4-bit 距离、4-bit lane 位图及变化字节，首条指令作为 seed，末尾添加 `8'hFF`。输入末尾补零到指令边界。

| 项目 | 大小 |
|---|---:|
| 原始 ELF `.text` | 2,423 bytes |
| 按 32-bit word 补齐后 | 2,424 bytes |
| Delta16 连续流（含 seed 和 `FF`） | 1,759 bytes |
| RAM/JTAG word 打包后（含末尾 padding） | 1,760 bytes |
| 按 word-padded `.text` 计算的节省 | 27.39% |

这里报告的是编码后实际 RAM 字节数，含终止符和末尾对齐，不含块头（当前单流格式没有块头）。

## Verilator 系统验证

运行：

```powershell
.\script\test_dhrystone_servant_compressed.ps1
```

脚本会编译 Dhrystone、提取 `.text`、产生 Delta16 RAM 初始化字，再运行单核 1-bit SERV 系统 testbench。testbench 用 loader 总线将编码流写进 `0x2000` 源区，触发 RESUME，等待解压完成和 CPU reset 释放，最后将目标区全部 606 words 与原始 `.text` 逐 word 比对。结果：`PASS: Dhrystone RV32I image decompressed byte-for-byte (606 words)`。

仿真只验证编译后的 Dhrystone 指令/常量映像通过 loader 接口和硬件解压器后逐字还原；仿真没有运行完整 Dhrystone 循环。随后已在 Tang Nano 4K 实板运行完整程序，结果如下。

## Tang Nano 4K 实板验证

日期：2026-12-01。目标器件 `GW1NSR-LV4CQN48PC6/I5`，Gowin USB Debugger 通道 0。先用 Gowin Programmer 执行 SRAM Program and Verify，工具返回 `Verify success`；位流 `SecurityBit: OFF`，SHA-256 `06BE6789E9B6080063328AE5E8B552CD71A21D3ADD8A33F1B34AFD168673BE9E`。构建脚本通过在 P&R 前执行 `set_option -bit_security 0` 产生该位流。

USER1 下载 `dhrystone.delta16.bin` 到 SERV RAM `0x2000..0x26DF`（1,760 bytes / 440 words），loader 读回 440 words 与文件完全一致并发出 RESUME。SERV 完成解压后执行了 Dhrystone 2.1 的 20,000 次循环。随后通过 USER1 暂停 CPU 并读取结果 mailbox `0x3FFC`：返回 `0xA0290B08`，最高位通过标志为 1；低 31 位 cycle 数为 539,560,712。检查后恢复 SERV。该 cycle 数按系统配置时钟 27 MHz 折算约 19.984 秒，但板上实际系统时钟未独立测量，因此该时间是名义值。

本次只配置 FPGA SRAM 并写 SERV 片上 RAM，未写 Flash。可复查日志在忽略目录 `build/tangnano4k_dhrystone_program.log` 和 `build/tangnano4k_dhrystone_load.log`。物理 TCK 未测量；Gowin 的 `TA1132` 时钟识别警告仍待时序约束审查。

## 可复现产物

以下产物留在 Git 忽略的 `build/dhrystone_servant_compressed/`：

- `dhrystone.elf`：编译链接后的固件。
- `dhrystone.text.bin`：真实 `.text` 输入，2,423 bytes，SHA-256 `E9A4D20C3A944C678EFF95183313B19CFE4E07766F9DFA6FCFB4A8F88C889CD5`。
- `dhrystone.delta16.bin`：终止和 RAM 对齐后的压缩映像，1,760 bytes，SHA-256 `658E2A8BBFC0D71AE9A286A2A157668861D39E4B6357697CA59B8A938C5EDBF9`。
- `dhrystone.delta16.hex`、`dhrystone.expected.hex`：testbench 使用的压缩 RAM 字和逐字比较基准。
- `build_and_test.log`：编译、ISA 属性、压缩大小和仿真结果。
