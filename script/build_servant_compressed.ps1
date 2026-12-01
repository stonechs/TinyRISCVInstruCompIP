param(
    [string]$GowinRoot = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$fusesoc = Join-Path $env:APPDATA 'Python\Python312\Scripts\fusesoc.exe'
$gwSh = Join-Path $GowinRoot 'IDE\bin\gw_sh.exe'
$gwJtagSource = Join-Path $GowinRoot 'IDE\data\ipcores\gw_jtag.v'
$buildPath = Join-Path $repoRoot 'build\stonechs_compip_servant_compressed_0.1.0\tangnano4k_compressed'
$tclPath = Join-Path $buildPath 'edalize_gowin_template.tcl'

foreach ($path in @($fusesoc, $gwSh, $gwJtagSource)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing build dependency: $path" }
}

Push-Location $repoRoot
try {
    & $fusesoc --config .\fusesoc.conf --cores-root . run --setup `
        --target=tangnano4k_compressed stonechs:compip:servant_compressed
    if ($LASTEXITCODE -ne 0) { throw "FuseSoC setup failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}

if (-not (Test-Path -LiteralPath $tclPath -PathType Leaf)) {
    throw "FuseSoC did not generate the Gowin Tcl file: $tclPath"
}

# Edalize emits Windows backslashes in Tcl quoted strings; Tcl treats sequences
# such as \t and \r as escapes, so normalize them before running Gowin.
$tclText = [IO.File]::ReadAllText($tclPath).Replace([string][char]92, '/')
$gwJtagBuildPath = Join-Path $buildPath 'src\gw_jtag.v'
Copy-Item -LiteralPath $gwJtagSource -Destination $gwJtagBuildPath -Force
$gwJtagTclLine = 'add_file -type verilog "src/gw_jtag.v"'
if (-not $tclText.Contains($gwJtagTclLine)) {
    $anchor = 'run syn'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find synthesis command in Gowin Tcl' }
    $tclText = $tclText.Replace($anchor, "$gwJtagTclLine`n$anchor")
}
$bitSecurityOption = 'set_option -bit_security 0'
if ($tclText -notmatch '(?m)^set_option -bit_security 0$') {
    $anchor = 'run pnr'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find P&R command in Gowin Tcl' }
    $tclText = $tclText.Replace($anchor, "$bitSecurityOption`n$anchor")
}
[IO.File]::WriteAllText($tclPath, $tclText, [Text.UTF8Encoding]::new($false))

$env:PATH = (Split-Path -Parent $gwSh) + ';' + $env:PATH
Push-Location $buildPath
try {
    & make -B
    if ($LASTEXITCODE -ne 0) { throw "Gowin synthesis/P&R failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}

$bitstream = Join-Path $buildPath 'impl\pnr\project.fs'
if (-not (Test-Path -LiteralPath $bitstream -PathType Leaf)) {
    throw "Gowin completed without the expected SRAM bitstream: $bitstream"
}
Get-FileHash -LiteralPath $bitstream -Algorithm SHA256 | Format-List
Get-Item -LiteralPath $bitstream | Select-Object FullName, Length, LastWriteTime
