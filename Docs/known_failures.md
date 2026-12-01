# 已知问题与失败记录

更新日期：2026-12-01

## Verilator 5.055 的时间 API 兼容

- 现象：旧仿真 harness 调用 `VerilatedContext::eventsPending()` / `nextTimeSlot()`，在本机 Verilator 5.055 下 C++ 编译失败。
- 处理：root decoder/system harness 与第三方同步 USER1 harness 改为 `context.timeInc(1)` 驱动 timed model；三个目标仿真均已在当前工具链重跑通过。
- 适用范围：当前 Windows oss-cad-suite Verilator 和 MinGW 环境；若切换版本需重新核对 API。

## Windows Verilator `--binary` 构建脚本

- 现象：整机 testbench 用 Verilator `--binary` 触发 bundled make 后报 `CreateProcess(NULL, uname -s, ...) failed` 及 `0 was unexpected at this time`，模型 C++ 未能打包为可运行仿真。
- 处理：改用 `--cc --timing` 生成 C++，再用本机 g++ 显式编译 Verilator runtime 和模型，最后执行仿真。系统集成 testbench 已通过。
- 影响：系统仿真脚本需要可用的 `g++`；编译会输出若干 oss-cad-suite/MinGW 头文件告警，不影响本轮通过结果。

## SERV reset 释放断言提前一个时钟

- 现象：系统 testbench 在 `decompress_done` 首次为高的同一采样点立即断言 CPU reset 已撤销，报告 `SERV was not released`。
- 原因：系统控制寄存器在观察到解码器 `done` 后，于下一个系统时钟沿置位 `cpu_booted`；reset 释放按同步节拍晚一个周期，RTL 行为符合设计。
- 处理：testbench 在 `decompress_done` 后等待 reset 实际撤销，再核验共享目标 RAM 中的解码指令；系统仿真通过。

## P&R 时钟识别警告

- 现象：Gowin P&R 报 `WARN (TA1132): 'tck_pad_i' was determined to be a clock but was not created.`
- 当前解释：USER1 loader 选择系统时钟同步采样；P&R 仍从 Gowin JTAG primitive 的时钟输出路径识别到 TCK。此警告本身不能证明同步采样不工作，也不等于外部 TCK 时序已签核。
- 后续：在实板前复核 SDC 对 TCK 输入和同步链采样的约束，并用实际 TCK 频率验证。
