param(
    [string]$DhrystoneSourceDir = 'D:\2026work\FPGASERV\build\dhrystone_rv32i_width1_compare_20261129',
    [string]$GccBin = (Join-Path $env:APPDATA 'xPacks\riscv-none-elf-gcc\xpack-riscv-none-elf-gcc-15.2.0-1\bin'),
    [int]$History = 16
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$buildScript = Join-Path $PSScriptRoot 'build_software_boot_images.ps1'
$imagesDir = Join-Path $repoRoot 'build\software_boot\images'
$stage0Bin = Join-Path $imagesDir 'stage0.bin'
$stage0Hex = Join-Path $imagesDir 'stage0.hex'
$compressedHex = Join-Path $repoRoot 'build\software_boot\dhrystone.delta16.hex'
$expectedHex = Join-Path $repoRoot 'build\software_boot\dhrystone.expected_0x400.hex'
$simDir = Join-Path $repoRoot 'build\software_boot\verilator'
$log = Join-Path $simDir 'test.log'

New-Item -ItemType Directory -Path $simDir -Force | Out-Null
& $buildScript -DhrystoneSourceDir $DhrystoneSourceDir -GccBin $GccBin -History $History 2>&1 |
    Tee-Object -FilePath $log
if ($LASTEXITCODE -ne 0) { throw "Software boot image build failed: $LASTEXITCODE" }

# $readmemh reads 32-bit RAM words; convert stage-0 bytes into little-endian words.
$stage0Bytes = [IO.File]::ReadAllBytes($stage0Bin)
$stage0Lines = for ($offset = 0; $offset -lt $stage0Bytes.Length; $offset += 4) {
    $lane = for ($i = 0; $i -lt 4; $i++) {
        if ($offset + $i -lt $stage0Bytes.Length) { '{0:x2}' -f $stage0Bytes[$offset + $i] }
        else { '00' }
    }
    ($lane[3], $lane[2], $lane[1], $lane[0]) -join ''
}
Set-Content -LiteralPath $stage0Hex -Value $stage0Lines -Encoding ascii

$stage0Words = [int][Math]::Ceiling($stage0Bytes.Length / 4.0)
$compressedWords = [int](Get-Content -LiteralPath $compressedHex | Measure-Object -Line).Lines
$expectedWords = [int](Get-Content -LiteralPath $expectedHex | Measure-Object -Line).Lines

& (Join-Path $PSScriptRoot 'test_servant_compressed_system.ps1') `
    -OutputDir 'build\software_boot\verilator' `
    -CompressedHex $compressedHex -ExpectedHex $expectedHex `
    -Stage0Hex $stage0Hex -Stage0Words $stage0Words `
    -CompressedWords $compressedWords -ExpectedWords $expectedWords 2>&1 |
    Tee-Object -FilePath $log -Append
if ($LASTEXITCODE -ne 0) { throw "Software-start Dhrystone simulation failed: $LASTEXITCODE" }
