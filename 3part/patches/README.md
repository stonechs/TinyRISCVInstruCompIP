# 第三方快照本地补丁

来源快照和原始基线见 `../GoWinJtagLoader/THIRD_PARTY.md`。以下修改仅供 CompIP 集成使用，不代表已回馈上游。

## GoWinJtagLoader

### `script/tangnano4k_jtag_word_loader.py`

- 增加 `--base-address` 整数参数，支持十进制或 `0x` 前缀；默认 0 保持旧行为。
- 对基址执行非负、4 字节对齐和 RAM 范围检查。
- 将 write、readback 地址都设置为基址，并在镜像信息和 mismatch 报告中显示实际地址。
- 抽出 `validate_image_range()` 供 CLI 和离线单元测试共用；新增测试覆盖 `0x2000`、未对齐、负数和越界。
- CompIP 用法：`python .\3part\GoWinJtagLoader\script\tangnano4k_jtag_word_loader.py image.bin --base-address 0x2000`。

### `script/test_jtag_user1_word_loader_sync.ps1`

- 将生成 harness 从 `eventsPending()/nextTimeSlot()` 改成 `timeInc(1)`，用于本机 Verilator 5.055。
- 本补丁仅修测试 harness 的时间推进，不改变 JTAG RTL。

### `script/test_tangnano4k_jtag_word_loader_cli.py`

- 增加 `--base-address` 解析、4-byte 对齐和 RAM 越界的离线测试；不连接 FPGA 或修改板上 RAM。
