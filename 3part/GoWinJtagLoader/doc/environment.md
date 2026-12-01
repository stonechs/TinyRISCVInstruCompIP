# 已核验构建环境

此表记录源项目在 Windows 主机上的可用工具链，路径和版本可能因机器而异。使用前先检查本机安装。

| 工具 | 已记录版本/路径 | 用途 |
|---|---|---|
| Gowin EDA Education | V1.9.11.03；`C:\Gowin\Gowin_V1.9.11.03_Education_x64` | GW1NSR-LV4C 构建、P&R、Programmer |
| FuseSoC | 2.4.7；Python Scripts 下的 `fusesoc.exe` | 生成 Tang Nano 4K 工程 |
| Edalize | 0.6.8 | FuseSoC Gowin flow |
| Verilator | 5.055 devel；OSS CAD Suite | RTL/SystemVerilog 测试 |
| C++ 编译器 | WinLibs g++ 16.2.0 | 编译 Verilator 仿真模型 |
| Python | 3.12.10 | D2XX/MPSSE CLI 与离线测试 |
| D2XX | `C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\ftd2xx.dll` | Tang Nano 4K 主机通信 |

FuseSoC 工程展开无需 Gowin P&R；Gowin 构建需要有效 `gw_sh.exe` 与厂商 `gw_jtag.v`。CLI 的默认 D2XX 路径可通过 `--ftd2xx` 覆盖。工具链记录源自 `FPGASERV` 项目环境表；本次独立目录只核对了 FuseSoC 2.4.7 可执行文件、Gowin `gw_sh.exe` 和 Verilator 仿真可用性，没有重新安装或修改系统设置。
