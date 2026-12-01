[CmdletBinding()]
param(
    [string]$OutputDir = 'build\jtag_word_loader_stage4_system',
    [ValidateSet(1, 4, 8, 16, 32)]
    [int]$ServWidth = 1,
    [ValidateSet(0, 1)]
    [int]$ServCompress = 0
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$out = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
$obj = Join-Path $out 'verilator_obj'
$log = Join-Path $out 'test.log'
$toolBinDir = Split-Path -Parent (Get-Command verilator -ErrorAction Stop).Source
$verilator = Join-Path $toolBinDir 'verilator_bin.exe'
$verilatorRoot = Join-Path (Split-Path -Parent $toolBinDir) 'share\verilator'
$compiler = (Get-Command g++ -ErrorAction Stop).Source
$rtl = @((Get-ChildItem (Join-Path $repoRoot 'rtl') -Filter '*.v' -File).FullName) +
       @((Get-ChildItem (Join-Path $repoRoot 'servile') -Filter '*.v' -File).FullName) +
       @((Join-Path $repoRoot 'servant\servant.v'),
         (Join-Path $repoRoot 'servant\servant_gpio.v'),
         (Join-Path $repoRoot 'servant\servant_mux.v'),
         (Join-Path $repoRoot 'servant\servant_timer.v'),
         (Join-Path $repoRoot 'servant\servant_debug_mailbox.v'),
         (Join-Path $repoRoot 'servant\servant_ram.v'),
         (Join-Path $repoRoot 'servant\servant_jtag_ram_system.v'),
         (Join-Path $repoRoot 'servant\jtag_user1_word_loader_core.v'),
         (Join-Path $repoRoot 'servant\jtag_user1_word_loader_ram.v'),
         (Join-Path $repoRoot 'servant\jtag_user1_word_loader_ip.v'),
         (Join-Path $repoRoot 'bench\jtag_user1_word_loader_system_tb.v'))
$mainCpp = Join-Path $obj 'main.cpp'
$timeStub = Join-Path $obj 'time_stub.cpp'
$exe = Join-Path $obj 'jtag_user1_word_loader_system_tb.exe'

$env:VERILATOR_ROOT = $verilatorRoot
New-Item -ItemType Directory -Path $obj -Force | Out-Null
"Verilator: $(& $verilator --version 2>&1)" | Set-Content -LiteralPath $log -Encoding utf8
"C++ compiler: $(& $compiler --version 2>&1 | Select-Object -First 1)" | Add-Content -LiteralPath $log -Encoding utf8

Push-Location $repoRoot
try {
    & $verilator --cc --timing --top-module jtag_user1_word_loader_system_tb "-GSERV_WIDTH=$ServWidth" "-GSERV_COMPRESS=$ServCompress" -Wno-fatal -Wno-TIMESCALEMOD --Mdir $obj @rtl 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "Verilator failed: $LASTEXITCODE" }
    @'
#include "Vjtag_user1_word_loader_system_tb.h"
#include "verilated.h"
int main(int argc, char** argv) {
  VerilatedContext context; context.commandArgs(argc, argv);
  Vjtag_user1_word_loader_system_tb top{&context};
  while (!context.gotFinish()) { top.eval(); if (!top.eventsPending()) break; context.time(top.nextTimeSlot()); }
  top.final(); return 0;
}
'@ | Set-Content -LiteralPath $mainCpp -Encoding ascii
    'double sc_time_stamp() { return 0.0; }' | Set-Content -LiteralPath $timeStub -Encoding ascii
    $generated = Get-ChildItem $obj -Filter 'Vjtag_user1_word_loader_system_tb*.cpp' -File | ForEach-Object FullName
    $runtime = @((Join-Path $verilatorRoot 'include\verilated.cpp'), (Join-Path $verilatorRoot 'include\verilated_timing.cpp'), (Join-Path $verilatorRoot 'include\verilated_threads.cpp'))
    $compileArgs = @('-std=c++20', '-O1', '-D_GLIBCXX_USE_CXX11_ABI=0', "-I$obj", "-I$(Join-Path $verilatorRoot 'include')", "-I$(Join-Path $verilatorRoot 'include\vltstd')") + $generated + @($mainCpp, $timeStub) + $runtime + @('-o', $exe)
    & $compiler @compileArgs 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "C++ compilation failed: $LASTEXITCODE" }
    & $exe 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "SoC integration simulation failed: $LASTEXITCODE" }
} finally { Pop-Location }
