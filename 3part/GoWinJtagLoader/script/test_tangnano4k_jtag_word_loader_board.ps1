[CmdletBinding()]
param(
    [string]$Bitstream = 'build\tangnano4k\impl\pnr\project.fs',
    [string]$Image,
    [ValidateRange(0, 1)]
    [int]$Channel = 0,
    [string]$ProgrammerCli = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\programmer_cli.exe',
    [string]$Ftd2xx = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\Programmer\bin\ftd2xx.dll',
    [string]$Python = 'python'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$bitstreamPath = if ([IO.Path]::IsPathRooted($Bitstream)) {
    [IO.Path]::GetFullPath($Bitstream)
} else {
    [IO.Path]::GetFullPath((Join-Path $repoRoot $Bitstream))
}
foreach ($path in @($bitstreamPath, $ProgrammerCli, $Ftd2xx)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Required file not found: $path"
    }
}

$logDir = Join-Path $repoRoot 'build\jtag_word_loader_cli_logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (-not $Image) {
    $Image = Join-Path $logDir "board-test-16k-$stamp.bin"
    $bytes = New-Object byte[] 16384
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        $bytes[$i] = [byte](($i * 73 + ($i -shr 3) * 19 + 0x5A) -band 0xFF)
    }
    [IO.File]::WriteAllBytes($Image, $bytes)
} else {
    $Image = if ([IO.Path]::IsPathRooted($Image)) {
        [IO.Path]::GetFullPath($Image)
    } else {
        [IO.Path]::GetFullPath((Join-Path $repoRoot $Image))
    }
    if (-not (Test-Path -LiteralPath $Image -PathType Leaf)) {
        throw "Input image not found: $Image"
    }
}

$programLog = Join-Path $logDir "board-program-$stamp.log"
$loaderLog = Join-Path $logDir "board-load-$stamp.log"
$programArgs = @(
    '--device', 'GW1NSR-4C',
    '--operation_index', '4',
    '--fsFile', $bitstreamPath,
    '--frequency', '2.5MHz',
    '--channel', "$Channel",
    '--cable', 'Gowin USB Cable(FT2CH)'
)
$programOutput = & $ProgrammerCli @programArgs 2>&1
$programExit = $LASTEXITCODE
$programText = ($programOutput | ForEach-Object { "$_" }) -join [Environment]::NewLine
[IO.File]::WriteAllText($programLog, $programText + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
Write-Host $programText
if ($programExit -ne 0 -or $programText -notmatch '(?im)\bVerify\s+success\b') {
    throw "SRAM programming/verify failed. See $programLog"
}

$smoke = Join-Path $PSScriptRoot 'test_tangnano4k_jtag_word_loader_smoke.py'
$smokeLog = Join-Path $logDir "board-smoke-$stamp.log"
& $Python $smoke --ftd2xx $Ftd2xx --channel "$Channel" --log $smokeLog
if ($LASTEXITCODE -ne 0) {
    throw "JTAG loader smoke test failed. See $smokeLog"
}

$loader = Join-Path $PSScriptRoot 'tangnano4k_jtag_word_loader.py'
$loaderArgs = @($loader, $Image, '--ftd2xx', $Ftd2xx, '--channel', "$Channel", '--log', $loaderLog)
& $Python @loaderArgs
if ($LASTEXITCODE -ne 0) {
    throw "JTAG RAM load/readback failed. See $loaderLog"
}

Write-Host "BOARD TEST: PASS"
Write-Host "Image: $Image"
Write-Host "Programmer log: $programLog"
Write-Host "Smoke log: $smokeLog"
Write-Host "Loader log: $loaderLog"
