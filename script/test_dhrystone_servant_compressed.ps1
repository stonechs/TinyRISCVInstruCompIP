param(
    [string]$DhrystoneSourceDir = 'D:\2026work\FPGASERV\build\dhrystone_rv32i_width1_compare_20261129',
    [string]$GccBin = (Join-Path $env:APPDATA 'xPacks\riscv-none-elf-gcc\xpack-riscv-none-elf-gcc-15.2.0-1\bin'),
    [int]$History = 16
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$buildDir = Join-Path $repoRoot 'build\dhrystone_servant_compressed'
$sourceCopy = Join-Path $buildDir 'source'
$encoder = Join-Path $PSScriptRoot 'encode_delta16_stream.py'
$gcc = Join-Path $GccBin 'riscv-none-elf-gcc.exe'
$objcopy = Join-Path $GccBin 'riscv-none-elf-objcopy.exe'
$readelf = Join-Path $GccBin 'riscv-none-elf-readelf.exe'
$requiredFiles = @('dhry_1.c', 'dhry_2.c', 'dhry.h', 'runtime_fixed.c', 'start.S', 'link.ld')

foreach ($file in $requiredFiles) {
    $path = Join-Path $DhrystoneSourceDir $file
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing Dhrystone source/build input: $path"
    }
}
foreach ($tool in @($gcc, $objcopy, $readelf)) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) {
        throw "Missing xPack RISC-V tool: $tool"
    }
}

New-Item -ItemType Directory -Path $sourceCopy -Force | Out-Null
foreach ($file in $requiredFiles) {
    Copy-Item -LiteralPath (Join-Path $DhrystoneSourceDir $file) `
        -Destination (Join-Path $sourceCopy $file) -Force
}

$elf = Join-Path $buildDir 'dhrystone.elf'
$map = Join-Path $buildDir 'dhrystone.map'
$rawBin = Join-Path $buildDir 'dhrystone.text.bin'
$compressedBin = Join-Path $buildDir 'dhrystone.delta16.bin'
$compressedHex = Join-Path $buildDir 'dhrystone.delta16.hex'
$expectedHex = Join-Path $buildDir 'dhrystone.expected.hex'
$log = Join-Path $buildDir 'build_and_test.log'
New-Item -ItemType Directory -Path $buildDir -Force | Out-Null

$compileArgs = @(
    '-std=gnu89', '-DTIME', '-DDHRY_ITERS=20000', '-O3',
    '-ffreestanding', '-fno-builtin', '-fno-common', '-fno-strict-aliasing',
    '-march=rv32i_zicsr', '-mabi=ilp32', '-nostdlib', '-nostartfiles',
    '-Wl,--no-relax', "-Wl,-T,$(Join-Path $sourceCopy 'link.ld')",
    "-Wl,-Map,$map",
    (Join-Path $sourceCopy 'start.S'),
    (Join-Path $sourceCopy 'dhry_1.c'),
    (Join-Path $sourceCopy 'dhry_2.c'),
    (Join-Path $sourceCopy 'runtime_fixed.c'),
    '-o', $elf
)

Push-Location $repoRoot
try {
    & $gcc @compileArgs 2>&1 | Tee-Object -FilePath $log
    if ($LASTEXITCODE -ne 0) { throw "Dhrystone RV32I compile failed: $LASTEXITCODE" }

    Write-Output '--- linked ISA attributes ---' | Tee-Object -FilePath $log -Append
    & $readelf -A $elf 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "readelf failed: $LASTEXITCODE" }

    & $objcopy -O binary -j .text $elf $rawBin 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "objcopy failed: $LASTEXITCODE" }

    & python $encoder $rawBin --history $History `
        --compressed-bin $compressedBin --compressed-hex $compressedHex `
        --expected-hex $expectedHex 2>&1 | Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "Delta16 encoding failed: $LASTEXITCODE" }

    $compressedWords = [int]((Get-Item -LiteralPath $compressedBin).Length / 4)
    $expectedWords = [int][Math]::Ceiling((Get-Item -LiteralPath $rawBin).Length / 4.0)
    .\script\test_servant_compressed_system.ps1 `
        -OutputDir 'build\dhrystone_servant_compressed\verilator' `
        -CompressedHex $compressedHex -ExpectedHex $expectedHex `
        -CompressedWords $compressedWords -ExpectedWords $expectedWords 2>&1 |
        Tee-Object -FilePath $log -Append
    if ($LASTEXITCODE -ne 0) { throw "Dhrystone decompression simulation failed: $LASTEXITCODE" }

    Write-Output '--- artifacts ---' | Tee-Object -FilePath $log -Append
    Get-FileHash -LiteralPath $rawBin,$compressedBin -Algorithm SHA256 |
        Format-Table -AutoSize | Out-String | Tee-Object -FilePath $log -Append
    Get-Item -LiteralPath $elf,$rawBin,$compressedBin |
        Select-Object Name,Length | Format-Table -AutoSize | Out-String |
        Tee-Object -FilePath $log -Append
} finally {
    Pop-Location
}
