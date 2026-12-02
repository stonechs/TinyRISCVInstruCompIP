param(
    [string]$DhrystoneSourceDir = 'D:\2026work\FPGASERV\build\dhrystone_rv32i_width1_compare_20261129',
    [string]$GccBin = (Join-Path $env:APPDATA 'xPacks\riscv-none-elf-gcc\xpack-riscv-none-elf-gcc-15.2.0-1\bin'),
    [int]$History = 16
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$buildDir = Join-Path $repoRoot 'build\software_boot'
$sourceCopy = Join-Path $buildDir 'source'
$imagesDir = Join-Path $buildDir 'images'
$gcc = Join-Path $GccBin 'riscv-none-elf-gcc.exe'
$objcopy = Join-Path $GccBin 'riscv-none-elf-objcopy.exe'
$readelf = Join-Path $GccBin 'riscv-none-elf-readelf.exe'
$stage0Source = Join-Path $repoRoot 'software\stage0.S'
$stage0Linker = Join-Path $repoRoot 'software\stage0.ld'
$dhrystoneLinker = Join-Path $repoRoot 'software\dhrystone_link_0x400.ld'
$encoder = Join-Path $PSScriptRoot 'encode_delta16_stream.py'
$requiredFiles = @('dhry_1.c', 'dhry_2.c', 'dhry.h', 'runtime_fixed.c', 'start.S')

foreach ($file in $requiredFiles) {
    $path = Join-Path $DhrystoneSourceDir $file
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing Dhrystone source/build input: $path"
    }
}
foreach ($path in @($gcc, $objcopy, $readelf, $stage0Source, $stage0Linker, $dhrystoneLinker)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing software boot build input: $path"
    }
}

New-Item -ItemType Directory -Path $sourceCopy,$imagesDir -Force | Out-Null
foreach ($file in $requiredFiles) {
    Copy-Item -LiteralPath (Join-Path $DhrystoneSourceDir $file) `
        -Destination (Join-Path $sourceCopy $file) -Force
}

$stage0Elf = Join-Path $buildDir 'stage0.elf'
$stage0Bin = Join-Path $imagesDir 'stage0.bin'
$dhrystoneElf = Join-Path $buildDir 'dhrystone_0x400.elf'
$dhrystoneMap = Join-Path $buildDir 'dhrystone_0x400.map'
$textBin = Join-Path $buildDir 'dhrystone_0x400.text.bin'
$compressedBin = Join-Path $imagesDir 'dhrystone.delta16.bin'
$compressedHex = Join-Path $buildDir 'dhrystone.delta16.hex'
$expectedHex = Join-Path $buildDir 'dhrystone.expected_0x400.hex'

$stage0Args = @(
    '-march=rv32i', '-mabi=ilp32', '-nostdlib', '-nostartfiles',
    '-Wl,--no-relax', "-Wl,-T,$stage0Linker", $stage0Source,
    '-o', $stage0Elf
)
& $gcc @stage0Args
if ($LASTEXITCODE -ne 0) { throw "stage-0 compile failed: $LASTEXITCODE" }
& $objcopy -O binary -j .text $stage0Elf $stage0Bin
if ($LASTEXITCODE -ne 0) { throw "stage-0 objcopy failed: $LASTEXITCODE" }

$dhrystoneArgs = @(
    '-std=gnu89', '-DTIME', '-DDHRY_ITERS=20000', '-O3',
    '-ffreestanding', '-fno-builtin', '-fno-common', '-fno-strict-aliasing',
    '-march=rv32i_zicsr', '-mabi=ilp32', '-nostdlib', '-nostartfiles',
    '-Wl,--no-relax', "-Wl,-T,$dhrystoneLinker", "-Wl,-Map,$dhrystoneMap",
    (Join-Path $sourceCopy 'start.S'),
    (Join-Path $sourceCopy 'dhry_1.c'),
    (Join-Path $sourceCopy 'dhry_2.c'),
    (Join-Path $sourceCopy 'runtime_fixed.c'),
    '-o', $dhrystoneElf
)
& $gcc @dhrystoneArgs
if ($LASTEXITCODE -ne 0) { throw "Dhrystone compile failed: $LASTEXITCODE" }
& $readelf -A $dhrystoneElf
if ($LASTEXITCODE -ne 0) { throw "Dhrystone readelf failed: $LASTEXITCODE" }
& $objcopy -O binary -j .text $dhrystoneElf $textBin
if ($LASTEXITCODE -ne 0) { throw "Dhrystone objcopy failed: $LASTEXITCODE" }
& python $encoder $textBin --history $History `
    --compressed-bin $compressedBin --compressed-hex $compressedHex `
    --expected-hex $expectedHex
if ($LASTEXITCODE -ne 0) { throw "Delta16 encoding failed: $LASTEXITCODE" }

$stage0Bytes = (Get-Item -LiteralPath $stage0Bin).Length
$textBytes = (Get-Item -LiteralPath $textBin).Length
$compressedBytes = (Get-Item -LiteralPath $compressedBin).Length
if ($stage0Bytes -gt 0x400) { throw "stage-0 is too large for 0x0000..0x03FF: $stage0Bytes bytes" }
if ($textBytes -gt 0x1C00) { throw "Dhrystone .text exceeds 0x0400..0x1FFF: $textBytes bytes" }
if ($compressedBytes -gt 0x1F00) { throw "Compressed stream exceeds 0x2000..0x3EFF: $compressedBytes bytes" }

@(
    "stage0.bin: address=0x0000 bytes=$stage0Bytes",
    "dhrystone.delta16.bin: address=0x2000 bytes=$compressedBytes",
    "Dhrystone linked entry: 0x00000400",
    "Dhrystone text bytes: $textBytes",
    'Load stage0 with --base-address 0x0000 --no-resume, then load dhrystone.delta16.bin with --base-address 0x2000 to resume.'
) | Set-Content -LiteralPath (Join-Path $imagesDir 'README.txt') -Encoding utf8

Get-Item -LiteralPath $stage0Bin,$textBin,$compressedBin |
    Select-Object Name,Length | Format-Table -AutoSize
Write-Output "Software boot images: $imagesDir"
