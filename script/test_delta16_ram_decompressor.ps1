param(
    [string]$OutputDir = 'build\delta16_ram_decompressor_test'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$outputPath = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
$obj = Join-Path $outputPath 'verilator_obj'
$log = Join-Path $outputPath 'test.log'
$verilatorCommand = Get-Command verilator -ErrorAction Stop
$toolBinDir = Split-Path -Parent $verilatorCommand.Source
$verilator = Join-Path $toolBinDir 'verilator_bin.exe'
$verilatorRoot = Join-Path (Split-Path -Parent $toolBinDir) 'share\verilator'
$compiler = (Get-Command g++ -ErrorAction Stop).Source
$mainCpp = Join-Path $obj 'main.cpp'
$timeStub = Join-Path $obj 'time_stub.cpp'
$exe = Join-Path $obj 'delta16_ram_decompressor_tb.exe'

$env:VERILATOR_ROOT = $verilatorRoot
New-Item -ItemType Directory -Path $obj -Force | Out-Null
"Verilator: $(& $verilator --version 2>&1)" | Set-Content -LiteralPath $log -Encoding utf8
"C++ compiler: $(& $compiler --version 2>&1 | Select-Object -First 1)" | Add-Content -LiteralPath $log -Encoding utf8

Push-Location $repoRoot
try {
    & $verilator --cc --timing --top-module delta16_ram_decompressor_tb -Wno-fatal -Wno-TIMESCALEMOD `
        --Mdir $obj SRC\delta16_ram_decompressor.v bench\delta16_ram_decompressor_tb.v 2>&1 |
        Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "Verilator failed: $LASTEXITCODE" }

    @'
#include "Vdelta16_ram_decompressor_tb.h"
#include "verilated.h"
int main(int argc, char** argv) {
  VerilatedContext context; context.commandArgs(argc, argv);
  Vdelta16_ram_decompressor_tb top{&context};
  while (!context.gotFinish()) {
    top.eval();
    context.timeInc(1);
  }
  top.final(); return 0;
}
'@ | Set-Content -LiteralPath $mainCpp -Encoding ascii
    'double sc_time_stamp() { return 0.0; }' | Set-Content -LiteralPath $timeStub -Encoding ascii

    $generated = Get-ChildItem $obj -Filter 'Vdelta16_ram_decompressor_tb*.cpp' -File |
        ForEach-Object FullName
    $runtime = @(
        (Join-Path $verilatorRoot 'include\verilated.cpp'),
        (Join-Path $verilatorRoot 'include\verilated_timing.cpp'),
        (Join-Path $verilatorRoot 'include\verilated_threads.cpp')
    )
    $compileArgs = @('-std=c++20', '-O1', '-D_GLIBCXX_USE_CXX11_ABI=0', "-I$obj",
        "-I$(Join-Path $verilatorRoot 'include')",
        "-I$(Join-Path $verilatorRoot 'include\vltstd')") +
        $generated + @($mainCpp, $timeStub) + $runtime + @('-o', $exe)
    & $compiler @compileArgs 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "C++ compilation failed: $LASTEXITCODE" }

    & $exe 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "Decompressor simulation failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}
