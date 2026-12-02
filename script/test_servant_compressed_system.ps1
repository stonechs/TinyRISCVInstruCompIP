param(
    [string]$OutputDir = 'build\servant_compressed_system_test_manual',
    [string]$CompressedHex,
    [string]$ExpectedHex,
    [string]$Stage0Hex,
    [int]$Stage0Words = 0,
    [int]$CompressedWords = 0,
    [int]$ExpectedWords = 0
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$requiredImageInputs = @($CompressedHex, $ExpectedHex, $Stage0Hex)
if ($requiredImageInputs.Where({ [string]::IsNullOrWhiteSpace($_) }).Count -gt 0 -or
    $Stage0Words -lt 1 -or $CompressedWords -lt 1 -or $ExpectedWords -lt 1) {
    throw 'Supply Stage0Hex/Stage0Words, CompressedHex/CompressedWords, and ExpectedHex/ExpectedWords for the software-start testbench'
}
$outputPath = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
$obj = Join-Path $outputPath 'verilator_obj'
$verilatorCommand = Get-Command verilator -ErrorAction Stop
$toolBinDir = Split-Path -Parent $verilatorCommand.Source
$verilator = Join-Path $toolBinDir 'verilator_bin.exe'
$verilatorRoot = Join-Path (Split-Path -Parent $toolBinDir) 'share\verilator'
$compiler = (Get-Command g++ -ErrorAction Stop).Source
$mainCpp = Join-Path $obj 'main.cpp'
$timeStub = Join-Path $obj 'time_stub.cpp'
$exe = Join-Path $obj 'servant_compressed_system_tb.exe'

New-Item -ItemType Directory -Path $obj -Force | Out-Null
$env:VERILATOR_ROOT = $verilatorRoot
$servRoot = Join-Path $repoRoot '3part\GoWinJtagLoader'
$rtl = @(
    'SRC\delta16_ram_decompressor.v',
    'SRC\servant_compressed_system.v'
)
$rtl += Get-ChildItem (Join-Path $servRoot 'rtl') -Filter 'serv_*.v' -File |
    Where-Object { $_.Name -ne 'serv_synth_wrapper.v' } |
    ForEach-Object { $_.FullName }
$rtl += Get-ChildItem (Join-Path $servRoot 'servile') -Filter '*.v' -File |
    ForEach-Object { $_.FullName }
$rtl += @(
    (Join-Path $servRoot 'servant\servant.v'),
    (Join-Path $servRoot 'servant\servant_ram.v'),
    (Join-Path $servRoot 'servant\servant_mux.v'),
    (Join-Path $servRoot 'servant\servant_gpio.v'),
    (Join-Path $servRoot 'servant\servant_timer.v'),
    (Join-Path $servRoot 'servant\servant_debug_mailbox.v'),
    'bench\servant_compressed_system_tb.v'
)
$rtl = $rtl | ForEach-Object {
    if ([IO.Path]::IsPathRooted($_)) { $_ } else { Join-Path $repoRoot $_ }
}

Push-Location $repoRoot
try {
    & $verilator --cc --timing --top-module servant_compressed_system_tb `
        -Wno-fatal -Wno-TIMESCALEMOD --Mdir $obj @rtl
    if ($LASTEXITCODE -ne 0) { throw "Verilator failed: $LASTEXITCODE" }

    @'
#include "Vservant_compressed_system_tb.h"
#include "verilated.h"
int main(int argc, char** argv) {
  VerilatedContext context; context.commandArgs(argc, argv);
  Vservant_compressed_system_tb top{&context};
  while (!context.gotFinish()) {
    top.eval();
    context.timeInc(1);
  }
  top.final(); return 0;
}
'@ | Set-Content -LiteralPath $mainCpp -Encoding ascii
    'double sc_time_stamp() { return 0.0; }' | Set-Content -LiteralPath $timeStub -Encoding ascii

    $generated = Get-ChildItem $obj -Filter 'Vservant_compressed_system_tb*.cpp' -File |
        ForEach-Object FullName
    $runtime = @(
        (Join-Path $verilatorRoot 'include\verilated.cpp'),
        (Join-Path $verilatorRoot 'include\verilated_timing.cpp'),
        (Join-Path $verilatorRoot 'include\verilated_threads.cpp'),
        (Join-Path $verilatorRoot 'include\verilated_dpi.cpp')
    )
    $compileArgs = @('-std=c++20', '-O1', '-D_GLIBCXX_USE_CXX11_ABI=0', "-I$obj",
        "-I$(Join-Path $verilatorRoot 'include')",
        "-I$(Join-Path $verilatorRoot 'include\vltstd')") +
        $generated + @($mainCpp, $timeStub) + $runtime + @('-o', $exe)
    & $compiler @compileArgs
    if ($LASTEXITCODE -ne 0) { throw "C++ compilation failed: $LASTEXITCODE" }

    $sim = $exe
    $simArgs = @()
    if ($CompressedHex -or $ExpectedHex -or $Stage0Hex -or $Stage0Words -or $CompressedWords -or $ExpectedWords) {
        if (-not $CompressedHex -or -not $ExpectedHex -or -not $Stage0Hex -or
            $Stage0Words -lt 1 -or $CompressedWords -lt 1 -or $ExpectedWords -lt 1) {
            throw 'CompressedHex, ExpectedHex, Stage0Hex, Stage0Words, CompressedWords, and ExpectedWords must be supplied together'
        }
        $stage0Path = ([IO.Path]::GetFullPath($Stage0Hex)).Replace('\', '/')
        $compressedPath = ([IO.Path]::GetFullPath($CompressedHex)).Replace('\', '/')
        $expectedPath = ([IO.Path]::GetFullPath($ExpectedHex)).Replace('\', '/')
        $simArgs = @(
            "+stage0_hex=$stage0Path",
            "+stage0_words=$Stage0Words",
            "+compressed_hex=$compressedPath",
            "+expected_hex=$expectedPath",
            "+compressed_words=$CompressedWords",
            "+expected_words=$ExpectedWords"
        )
    }
    & $sim @simArgs
    if ($LASTEXITCODE -ne 0) { throw "Integrated SERV simulation failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}
