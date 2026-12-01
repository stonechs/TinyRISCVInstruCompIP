[CmdletBinding()]
param(
    [string]$OutputDir = 'build\jtag_word_loader_stage1'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$outputPath = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
$toolBinDir = Split-Path -Parent (Get-Command verilator -ErrorAction Stop).Source
$verilator = Join-Path $toolBinDir 'verilator_bin.exe'
$verilatorRoot = Join-Path (Split-Path -Parent $toolBinDir) 'share\verilator'
$compiler = (Get-Command g++ -ErrorAction Stop).Source
$core = Join-Path $repoRoot 'servant\jtag_user1_word_loader_core.v'
$testbench = Join-Path $repoRoot 'bench\jtag_user1_word_loader_tb.v'
$objDir = Join-Path $outputPath 'verilator_obj'
$mainCpp = Join-Path $objDir 'main.cpp'
$timeStub = Join-Path $objDir 'time_stub.cpp'
$exe = Join-Path $objDir 'jtag_user1_word_loader_tb.exe'
$logPath = Join-Path $outputPath 'test.log'

foreach ($path in @($verilator, (Join-Path $verilatorRoot 'include\verilated_std.sv'), $compiler)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing tool dependency: $path" }
}
$env:VERILATOR_ROOT = $verilatorRoot
New-Item -ItemType Directory -Path $objDir -Force | Out-Null
"Verilator: $(& $verilator --version 2>&1)" | Set-Content -LiteralPath $logPath -Encoding utf8
"C++ compiler: $(& $compiler --version 2>&1 | Select-Object -First 1)" | Add-Content -LiteralPath $logPath -Encoding utf8

Push-Location $repoRoot
try {
    $verilatorArgs = @('--cc', '--timing', '--top-module', 'jtag_user1_word_loader_tb',
        '-Wno-fatal', '-Wno-TIMESCALEMOD', '--Mdir', $objDir, $core, $testbench)
    & $verilator @verilatorArgs 2>&1 | Tee-Object -FilePath $logPath -Append
    if ($LASTEXITCODE -ne 0) { throw "Verilator failed with exit code $LASTEXITCODE" }

    $mainSource = @'
#include "Vjtag_user1_word_loader_tb.h"
#include "verilated.h"
int main(int argc, char** argv) {
  VerilatedContext context;
  context.commandArgs(argc, argv);
  Vjtag_user1_word_loader_tb top{&context};
  while (!context.gotFinish()) {
    top.eval();
    if (!top.eventsPending()) break;
    context.time(top.nextTimeSlot());
  }
  top.final();
  return 0;
}
'@
    Set-Content -LiteralPath $mainCpp -Value $mainSource -Encoding ascii
    'double sc_time_stamp() { return 0.0; }' | Set-Content -LiteralPath $timeStub -Encoding ascii

    $generatedCpp = Get-ChildItem $objDir -Filter 'Vjtag_user1_word_loader_tb*.cpp' -File | ForEach-Object FullName
    $runtimeCpp = @(
        (Join-Path $verilatorRoot 'include\verilated.cpp'),
        (Join-Path $verilatorRoot 'include\verilated_timing.cpp'),
        (Join-Path $verilatorRoot 'include\verilated_threads.cpp')
    )
    $compileArgs = @('-std=c++20', '-O1', '-D_GLIBCXX_USE_CXX11_ABI=0', "-I$objDir",
        "-I$(Join-Path $verilatorRoot 'include')", "-I$(Join-Path $verilatorRoot 'include\vltstd')") +
        $generatedCpp + @($mainCpp, $timeStub) + $runtimeCpp + @('-o', $exe)
    & $compiler @compileArgs 2>&1 | Tee-Object -FilePath $logPath -Append
    if ($LASTEXITCODE -ne 0) { throw "C++ compilation failed with exit code $LASTEXITCODE" }

    & $exe 2>&1 | Tee-Object -FilePath $logPath -Append
    if ($LASTEXITCODE -ne 0) { throw "Word-loader simulation failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}
