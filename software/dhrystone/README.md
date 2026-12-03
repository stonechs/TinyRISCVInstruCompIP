# Dhrystone 板级用例源码

本目录 `dhry_1.c`、`dhry_2.c`、`dhry.h` 来自本机既有的 Dhrystone 2.1 板测源码快照，原文件保留 Reinhold P. Weicker 等作者、日期和历史说明。快照未附明确许可条款；本目录保留原署名和来源，分发授权状态尚未核实。

`dhry_1.c` 为板级测试改动：默认执行 10 次，去掉启动等待与结果闪烁，按原自检项判断后写 GPIO，并向 RAM `0x3FFC` 写 `0xD1000000 | fail_code`。0 为通过，1–9 对应各自检分支，未完成时邮箱须预先清零。GPIO 地址 `0x40000000`，正常顶层 `o_led = ~gpio`，通过时写 1 点亮低电平 LED。

`start.S` 和 `runtime_fixed.c` 为原板测的无操作系统运行支持。链接脚本从 RAM 0 开始并限制 BSS、栈和邮箱空间。该 10 次用例用于功能检查，不用于报告 Dhrystone 性能。
