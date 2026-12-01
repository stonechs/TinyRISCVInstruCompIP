[CmdletBinding()]
param(
    [string]$OutputDir = 'build\jtag_user1_word_loader_sync',
    [int]$CaptureDelayNs = 1,
    [ValidateSet(0, 1)]
    [int]$CaptureLate = 1,
    [ValidateSet(0, 1)]
    [int]$CaptureBefore = 0,
    [ValidateSet(0, 1, 2)]
    [int]$DeassertMode = 0,
    [ValidateSet(8, 33)]
    [int]$User2ScanWidth = 33
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repoRoot = Split-Path -Parent $PSScriptRoot
$out = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
$obj = Join-Path $out 'verilator_obj'
$log = Join-Path $out 'test.log'
$toolBinDir = Split-Path -Parent (Get-Command verilator -ErrorAction Stop).Source
$verilator = Join-Path $toolBinDir 'verilator_bin.exe'
$verilatorRoot = Join-Path (Split-Path -Parent $toolBinDir) 'share\verilator'
$compiler = (Get-Command g++ -ErrorAction Stop).Source
$rtl = @((Join-Path $repoRoot 'servant\servant_ram.v'),
         (Join-Path $repoRoot 'servant\jtag_user1_word_loader_ram.v'),
         (Join-Path $repoRoot 'servant\jtag_user1_word_loader_sync_ip.v'),
         (Join-Path $repoRoot 'bench\jtag_user1_word_loader_sync_tb.v'))
$mainCpp = Join-Path $obj 'main.cpp'
$timeStub = Join-Path $obj 'time_stub.cpp'
$exe = Join-Path $obj 'jtag_user1_word_loader_sync_tb.exe'

$env:VERILATOR_ROOT = $verilatorRoot
New-Item -ItemType Directory -Path $obj -Force | Out-Null
"Verilator: $(& $verilator --version 2>&1)" | Set-Content -LiteralPath $log -Encoding utf8
"C++ compiler: $(& $compiler --version 2>&1 | Select-Object -First 1)" | Add-Content -LiteralPath $log -Encoding utf8

Push-Location $repoRoot
try {
    $savedErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $verilator --cc --timing --top-module jtag_user1_word_loader_sync_tb "-GUSER2_SCAN_WIDTH=$User2ScanWidth" -Wno-fatal -Wno-TIMESCALEMOD --Mdir $obj @rtl 2>&1 | Tee-Object -FilePath $log -Append
    $ErrorActionPreference = $savedErrorActionPreference
    if ($LASTEXITCODE -ne 0) { throw "Verilator failed: $LASTEXITCODE" }
    @'
#include "Vjtag_user1_word_loader_sync_tb.h"
#include "verilated.h"
int main(int argc, char** argv) {
  VerilatedContext context; context.commandArgs(argc, argv);
  Vjtag_user1_word_loader_sync_tb top{&context};
  while (!context.gotFinish()) { top.eval(); context.timeInc(1); }
  top.final(); return 0;
}
'@ | Set-Content -LiteralPath $mainCpp -Encoding ascii
    'double sc_time_stamp() { return 0.0; }' | Set-Content -LiteralPath $timeStub -Encoding ascii
    $generated = Get-ChildItem $obj -Filter 'Vjtag_user1_word_loader_sync_tb*.cpp' -File | ForEach-Object FullName
    $runtime = @((Join-Path $verilatorRoot 'include\verilated.cpp'), (Join-Path $verilatorRoot 'include\verilated_timing.cpp'), (Join-Path $verilatorRoot 'include\verilated_threads.cpp'))
    $compileArgs = @('-std=c++20', '-O1', '-D_GLIBCXX_USE_CXX11_ABI=0', "-I$obj", "-I$(Join-Path $verilatorRoot 'include')", "-I$(Join-Path $verilatorRoot 'include\vltstd')") + $generated + @($mainCpp, $timeStub) + $runtime + @('-o', $exe)
    $savedErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $compiler @compileArgs 2>&1 | Tee-Object -FilePath $log -Append
    $ErrorActionPreference = $savedErrorActionPreference
    if ($LASTEXITCODE -ne 0) { throw "C++ compilation failed: $LASTEXITCODE" }
    & $exe "+capture_delay_ns=$CaptureDelayNs" "+capture_late=$CaptureLate" "+capture_before=$CaptureBefore" "+deassert_mode=$DeassertMode" 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "Synchronous TCK simulation failed: $LASTEXITCODE" }
} finally { Pop-Location }
