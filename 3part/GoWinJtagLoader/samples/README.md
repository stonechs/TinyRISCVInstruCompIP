# 示例程序

`blinky.bin` 是 44 字节 raw 二进制演示程序，来自 FPGASERV 构建目录中已有的 `blinky_from_verified_hex.bin`。对应源文件是 `../sw/blinky.S`，初始化 HEX 是 `../sw/blinky.hex`。

可用 `python .\script\tangnano4k_jtag_word_loader.py .\samples\blinky.bin` 通过 USER1 loader 下载并逐字回读。需要 FPGA 已运行兼容的 loader 位流；该命令写入 SERV 片内 RAM，不写 Flash。
