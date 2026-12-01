# 第三方源码快照记录

- 组件：GoWinJtagLoader 中的 SERV/Servant SoC、Tang Nano 4K 集成及配套源码。
- 本地来源：`D:\2026work\GoWinJtagLoader`。
- 导入日期：2026-12-01。
- 导入方式：源码快照复制；不是 Git 子模块，快照内不含 `.git`。
- 来源 Git 基线：分支 `master`，提交 `75e07120d1db02c4e0fef9ce3b2e6f81ee9237bb`（2026-12-01，`release: archive GoWinJtagLoader v0.0.2`）；来源仓库未配置 Git remote。
- 来源状态：复制时源工作树有 32 项未提交/未跟踪变更。快照按该目录当时的实际文件复制，包含这些当前文件内容；因此它不等同于上述干净基线提交。
- 快照范围：保留项目源码、核心文件、脚本、文档、样例和测试平台；排除 `.git/`、`build/`、`dist/`、`release/`、PDF 和 Python 字节码文件。
- 导入核对：复制 100 个文件，约 652 KB；`LICENSE` 随快照保留（ISC）。

该目录用于本工程的第三方 SERV 验证环境。导入后仅对下列文件作项目所需的本地适配；完整记录见本仓库 `3part/patches/README.md`：

- `script/tangnano4k_jtag_word_loader.py`：增加 `--base-address`，用于把压缩镜像写入共享 RAM 中可配置的源区，默认值仍为 0。
- `script/test_tangnano4k_jtag_word_loader_cli.py`：增加基址解析、对齐和 RAM 范围离线测试。
- `script/test_jtag_user1_word_loader_sync.ps1`：把 harness 的 Verilator 时间推进 API 改为 `timeInc(1)`，兼容本机 Verilator 5.055。

其他适配优先放在本仓库 `SRC/`；不得在没有记录的情况下修改第三方快照内容。
