[CmdletBinding()]
param(
    [string]$SourceWorkDir = 'build\serv_gw_jtag_word_loader_stage3_resource\tangnano4k',
    [string]$OutputDir = 'build\serv_gw_jtag_word_loader_stage6_latched_dual\tangnano4k',
    [ValidateSet(0, 1)]
    [int]$WithCSR = 0,
    [ValidateSet(1, 4, 8, 16, 32)]
    [int]$ServWidth = 4,
    [ValidateSet(0, 1)]
    [int]$ServCompress = 0,
    [ValidateRange(0, 32)]
    [int]$JtagTckDelayStages = 8,
    [ValidateSet(0, 1)]
    [int]$JtagTckSync = 1,
    [ValidateSet(0, 1)]
    [int]$JtagDebugTrace = 0,
    [ValidateRange(8, 33)]
    [int]$JtagUser2ScanWidth = 8,
    [ValidateRange(1, 22)]
    [int]$JtagWordAddrWidth = 16,
    [ValidateSet(27, 54)]
    [int]$SysClockMHz = 27,
    [ValidateRange(0.1, 50.0)]
    [double]$JtagTckMHz = 1.0,
    [ValidateSet(0, 1)]
    [int]$SecurityBit = 0,
    [string]$GowinRoot = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64'
)

$ErrorActionPreference = 'Stop'
if ($JtagDebugTrace -eq 1 -and $JtagUser2ScanWidth -ne 33) {
    throw 'JtagDebugTrace=1 requires JtagUser2ScanWidth=33.'
}
$repoRoot = Split-Path -Parent $PSScriptRoot
$sourcePath = [IO.Path]::GetFullPath((Join-Path $repoRoot $SourceWorkDir))
$outputPath = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
    # Recreate the template from tracked FuseSoC sources when an ignored
    # historical build directory is unavailable (for example, after cleanup).
    $fusesoc = Get-Command 'fusesoc.exe' -ErrorAction SilentlyContinue
    if (-not $fusesoc) { $fusesoc = Get-Command 'fusesoc' -ErrorAction SilentlyContinue }
    if (-not $fusesoc) {
        $candidates = @()
        if ($env:APPDATA) {
            $candidates += Get-ChildItem -Path (Join-Path $env:APPDATA 'Python') -Filter 'fusesoc.exe' -File -Recurse -ErrorAction SilentlyContinue |
                Select-Object -ExpandProperty FullName
        }
        if ($env:LOCALAPPDATA) {
            $candidates += Get-ChildItem -Path (Join-Path $env:LOCALAPPDATA 'Programs\Python') -Filter 'fusesoc.exe' -File -Recurse -ErrorAction SilentlyContinue |
                Select-Object -ExpandProperty FullName
        }
        $fusesocPath = $candidates | Select-Object -First 1
    } else {
        $fusesocPath = $fusesoc.Source
    }
    if (-not $fusesocPath) { throw "Missing Gowin project template and FuseSoC is unavailable: $sourcePath" }
    Push-Location $repoRoot
    try {
        & $fusesocPath run --setup --target=tangnano4k servant
        if ($LASTEXITCODE -ne 0) { throw "FuseSoC setup failed with exit code $LASTEXITCODE" }
    } finally { Pop-Location }
    $generated = Get-ChildItem -Path (Join-Path $repoRoot 'build') -Directory -Filter 'award-winning_serv_servant_*' |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $generated) { throw 'FuseSoC setup completed without generating a servant build directory' }
    $sourcePath = Join-Path $generated.FullName 'tangnano4k'
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) { throw "Missing generated target directory: $sourcePath" }
}
if (Test-Path -LiteralPath $outputPath) { throw "Refusing to overwrite existing build: $outputPath" }

$gwSh = Join-Path $GowinRoot 'IDE\bin\gw_sh.exe'
$gwJtagSource = Join-Path $GowinRoot 'IDE\data\ipcores\gw_jtag.v'
foreach ($path in @($gwSh, $gwJtagSource)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing Gowin dependency: $path" }
}

New-Item -ItemType Directory -Path (Split-Path $outputPath -Parent) -Force | Out-Null
Copy-Item -LiteralPath $sourcePath -Destination $outputPath -Recurse
$sourceRoot = Join-Path $outputPath 'src\award-winning_serv_servant_1.4.0\servant'
foreach ($name in @(
    'servant_tangnano4k_word_loader.v',
    'servant_jtag_ram_system.v',
    'jtag_user1_word_loader_core.v',
    'jtag_user1_word_loader_ram.v',
    'jtag_user1_word_loader_ip.v',
    'jtag_user1_word_loader_sync_ip.v',
    'gw_jtag_user1_word_loader.v'
)) {
    Copy-Item -LiteralPath (Join-Path $repoRoot "servant\$name") -Destination (Join-Path $sourceRoot $name) -Force
}




$topPath = Join-Path $sourceRoot 'servant_tangnano4k_word_loader.v'
$topText = [IO.File]::ReadAllText($topPath)
$topText = $topText -replace 'parameter WITH_CSR\s*=\s*[01]', "parameter WITH_CSR = $WithCSR"
if ($topText -notmatch "parameter WITH_CSR = $WithCSR([,\r\n])") {
    throw 'Could not apply the requested SERV CSR parameter to the build top.'
}
$topText = $topText -replace 'parameter SERV_WIDTH\s*=\s*(1|4|8|16|32)', "parameter SERV_WIDTH = $ServWidth"
if ($topText -notmatch "parameter SERV_WIDTH = $ServWidth([,\r\n])") {
    throw 'Could not apply the requested SERV width to the build top.'
}
$topText = $topText -replace 'parameter SERV_COMPRESS\s*=\s*[01]', "parameter SERV_COMPRESS = $ServCompress"
if ($topText -notmatch "parameter SERV_COMPRESS = $ServCompress([,\r\n])") {
    throw 'Could not apply the requested SERV compressed-instruction setting to the build top.'
}
$topText = $topText -replace 'parameter JTAG_TCK_DELAY_STAGES\s*=\s*\d+', "parameter JTAG_TCK_DELAY_STAGES = $JtagTckDelayStages"
if ($topText -notmatch "parameter JTAG_TCK_DELAY_STAGES = $JtagTckDelayStages([,\r\n])") {
    throw 'Could not apply the requested JTAG TCK delay-stage setting to the build top.'
}
$topText = $topText -replace 'parameter JTAG_TCK_SYNC\s*=\s*[01]', "parameter JTAG_TCK_SYNC = $JtagTckSync"
if ($topText -notmatch "parameter JTAG_TCK_SYNC = $JtagTckSync([,\r\n])") {
    throw 'Could not apply the requested JTAG TCK synchronous-sampling setting to the build top.'
}
$topText = $topText -replace 'parameter JTAG_DEBUG_TRACE\s*=\s*[01]', "parameter JTAG_DEBUG_TRACE = $JtagDebugTrace"
if ($topText -notmatch "parameter JTAG_DEBUG_TRACE = $JtagDebugTrace([,\r\n])") {
    throw 'Could not apply the requested JTAG USER1 diagnostic setting to the build top.'
}
$topText = $topText -replace 'parameter JTAG_USER2_SCAN_WIDTH\s*=\s*\d+', "parameter JTAG_USER2_SCAN_WIDTH = $JtagUser2ScanWidth"
if ($topText -notmatch "parameter JTAG_USER2_SCAN_WIDTH = $JtagUser2ScanWidth([,\r\n])") {
    throw 'Could not apply the requested USER2 scan width to the build top.'
}
$topText = $topText -replace 'parameter JTAG_WORD_ADDR_WIDTH\s*=\s*\d+', "parameter JTAG_WORD_ADDR_WIDTH = $JtagWordAddrWidth"
if ($topText -notmatch "parameter JTAG_WORD_ADDR_WIDTH = $JtagWordAddrWidth([,\r\n])") {
    throw 'Could not apply the requested word address width to the build top.'
}
$pll54 = '.FCLKIN("27.0"), .IDIV_SEL(0), .FBDIV_SEL(1), .ODIV_SEL(16)'
$pll27 = '.FCLKIN("27.0"), .IDIV_SEL(1), .FBDIV_SEL(1), .ODIV_SEL(32)'
if ($SysClockMHz -eq 27) {
    if ($topText.Contains($pll54)) { $topText = $topText.Replace($pll54, $pll27) }
    elseif (-not $topText.Contains($pll27)) { throw 'Could not identify a supported PLL configuration for 27 MHz' }
    $pllMultiplier = '-multiply_by 1'
} else {
    if ($topText.Contains($pll27)) { $topText = $topText.Replace($pll27, $pll54) }
    elseif (-not $topText.Contains($pll54)) { throw 'Could not identify a supported PLL configuration for 54 MHz' }
    $pllMultiplier = '-multiply_by 2'
}
$sdcPath = Join-Path $outputPath 'src\award-winning_serv_servant_1.4.0\data\tangnano4k.sdc'
$sdcText = [IO.File]::ReadAllText($sdcPath)
$generatedClock = [regex]::Match($sdcText, '(?m)^create_generated_clock[^\r\n]*')
if (-not $generatedClock.Success -or $generatedClock.Value -notmatch '-multiply_by [12]') {
    throw 'Could not identify the PLL generated-clock constraint to update'
}
$updatedGeneratedClock = [regex]::Replace($generatedClock.Value, '-multiply_by [12]', $pllMultiplier)
$sdcText = $sdcText.Replace($generatedClock.Value, $updatedGeneratedClock)
[IO.File]::WriteAllText($sdcPath, $sdcText, [Text.UTF8Encoding]::new($false))
$sdcPath = Join-Path $outputPath 'src\award-winning_serv_servant_1.4.0\data\tangnano4k.sdc'
$sdcText = [IO.File]::ReadAllText($sdcPath)
$tckPeriodNs = (1000.0 / $JtagTckMHz).ToString('0.###', [Globalization.CultureInfo]::InvariantCulture)
$tckClock = "create_clock -name jtag_tck -period $tckPeriodNs [get_ports {tck_pad_i}]"
$sdcText = [regex]::Replace($sdcText, '(?m)^create_clock\s+-name\s+jtag_tck\b[^\r\n]*(?:\r?\n)?', '')
$sdcText = $sdcText.TrimEnd("`r", "`n") + [Environment]::NewLine + $tckClock + [Environment]::NewLine
[IO.File]::WriteAllText($sdcPath, $sdcText, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText($topPath, $topText, [Text.UTF8Encoding]::new($false))
foreach ($required in @('.o_wb_adr(loader_adr)', '.o_wb_cyc(loader_cyc)', '.o_serv_hold(cpu_hold)', '.o_status(loader_status)')) {
    if (-not $topText.Contains($required)) { throw "Current loader top is missing $required" }
}
$tclPath = Join-Path $outputPath 'edalize_gowin_template.tcl'
$tclText = [IO.File]::ReadAllText($tclPath).Replace([string][char]92, '/')
if ($tclText -notmatch '(?m)^set_option -top_module servant_tangnano4k_word_loader\r?$') {
    throw 'Gowin project is not set to servant_tangnano4k_word_loader'
}
if ($tclText -notmatch '(?m)^set_option -use_jtag_as_gpio 0$') {
    $anchor = 'set_option -top_module servant_tangnano4k_word_loader'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find JTAG GPIO option insertion point' }
    $tclText = $tclText.Replace($anchor, "$anchor`nset_option -use_jtag_as_gpio 0")
}
$securityOption = "set_option -bit_security $SecurityBit"
if ($tclText -match '(?m)^set_option -bit_security [01]$') {
    $tclText = $tclText -replace '(?m)^set_option -bit_security [01]$', $securityOption
} else {
    $anchor = 'set_option -top_module servant_tangnano4k_word_loader'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find Security Bit option insertion point' }
    $tclText = $tclText.Replace($anchor, "$anchor`n$securityOption")
}
if ($tclText -notmatch "(?m)^set_option -bit_security $SecurityBit$") {
    throw 'Could not apply the requested Gowin Security Bit setting.'
}
$vendorSource = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/gw_jtag.v"'
if (-not $tclText.Contains($vendorSource)) {
    $anchor = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/gw_jtag_user1_word_loader.v"'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find the USER1 wrapper source in Gowin Tcl' }
    $tclText = $tclText.Replace($anchor, "$anchor`n$vendorSource")
}
$genericIpSource = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/jtag_user1_word_loader_ip.v"'
if (-not $tclText.Contains($genericIpSource)) {
    $anchor = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/jtag_user1_word_loader_ram.v"'
    if (-not $tclText.Contains($anchor)) { throw 'Could not find the USER1 RAM controller source in Gowin Tcl' }
    $tclText = $tclText.Replace($anchor, "$anchor`n$genericIpSource")
}
$syncIpSource = 'add_file -type verilog "src/award-winning_serv_servant_1.4.0/servant/jtag_user1_word_loader_sync_ip.v"'
if (-not $tclText.Contains($syncIpSource)) {
    $anchor = $genericIpSource
    if (-not $tclText.Contains($anchor)) { throw 'Could not find the generic USER1 IP source insertion point' }
    $tclText = $tclText.Replace($anchor, "$anchor`n$syncIpSource")
}
[IO.File]::WriteAllText($tclPath, $tclText, [Text.UTF8Encoding]::new($false))
Copy-Item -LiteralPath $gwJtagSource -Destination (Join-Path $sourceRoot 'gw_jtag.v')

$env:Path = (Split-Path -Parent $gwSh) + ';' + $env:Path
Push-Location $outputPath
try {
    & make -B
    if ($LASTEXITCODE -ne 0) { throw "Gowin synthesis/P&R failed with exit code $LASTEXITCODE" }
} finally { Pop-Location }

$bitstream = Join-Path $outputPath 'impl\pnr\project.fs'
if (-not (Test-Path -LiteralPath $bitstream -PathType Leaf)) { throw "Missing bitstream: $bitstream" }
Get-FileHash -LiteralPath $bitstream -Algorithm SHA256 | Format-List
Get-Item -LiteralPath $bitstream | Select-Object FullName, Length, LastWriteTime

# Emit an editable Gowin IDE project from the exact file list used by Edalize.
$tclText = [IO.File]::ReadAllText((Join-Path $outputPath 'edalize_gowin_template.tcl'))
$deviceMatch = [regex]::Match($tclText, '(?m)^set_device\s+(\S+)')
$topMatch = [regex]::Match($tclText, '(?m)^set_option\s+-top_module\s+(\S+)')
if (-not $deviceMatch.Success -or -not $topMatch.Success) { throw 'Could not read device/top from Gowin Tcl project' }
$projectFiles = [System.Collections.Generic.List[string]]::new()
foreach ($match in [regex]::Matches($tclText, '(?m)^add_file\s+-type\s+(verilog|cst|sdc)\s+"([^"]+)"')) {
    $relativePath = $match.Groups[2].Value.Replace('/', '\')
    $absolutePath = Join-Path $outputPath $relativePath
    if (-not (Test-Path -LiteralPath $absolutePath -PathType Leaf)) { throw "Gowin project source is missing: $absolutePath" }
    $fileType = switch ($match.Groups[1].Value) { 'verilog' { 'file.verilog' } 'cst' { 'file.cst' } 'sdc' { 'file.sdc' } }
    $projectFiles.Add(('        <File path="{0}" type="{1}" enable="1"/>' -f $match.Groups[2].Value, $fileType))
}
if ($projectFiles.Count -lt 3) { throw 'Gowin Tcl project contains too few source files' }
$deviceName = 'GW1NSR-4C'
$deviceCode = 'gw1nsr4c-000'
$gprjPath = Join-Path $outputPath 'servant_tangnano4k_word_loader.gprj'
$gprjLines = @('<?xml version="1.0" encoding="UTF-8"?>', '<!DOCTYPE gowin-fpga-project>', '<Project>', '    <Template>FPGA</Template>', '    <Version>5</Version>', ('    <Device name="{0}" pn="{1}">{2}</Device>' -f $deviceName, $deviceMatch.Groups[1].Value, $deviceCode), '    <FileList>') + $projectFiles.ToArray() + @('    </FileList>', '</Project>')
[IO.File]::WriteAllLines($gprjPath, $gprjLines, [Text.UTF8Encoding]::new($false))
if (-not (Test-Path -LiteralPath $gprjPath -PathType Leaf)) { throw "Missing Gowin IDE project: $gprjPath" }
$version = (Get-Content -LiteralPath (Join-Path $repoRoot 'VERSION') -Raw).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "Invalid project VERSION: $version" }
$releaseDir = Join-Path $repoRoot "release/v$version"
New-Item -ItemType Directory -Path $releaseDir -Force | Out-Null
Copy-Item -LiteralPath $bitstream -Destination (Join-Path $releaseDir 'project.fs') -Force
Copy-Item -LiteralPath $gprjPath -Destination (Join-Path $releaseDir 'servant_tangnano4k_word_loader.gprj') -Force
$releaseSource = Join-Path $releaseDir 'src'
if (Test-Path -LiteralPath $releaseSource) { Remove-Item -LiteralPath $releaseSource -Recurse -Force }
Copy-Item -LiteralPath (Join-Path $outputPath 'src') -Destination $releaseSource -Recurse
foreach ($artifact in @(
    @{ Source = (Join-Path $outputPath 'impl\pnr\project.rpt.txt'); Name = 'project.rpt.txt' },
    @{ Source = (Join-Path $outputPath 'impl\gwsynthesis\project_syn_rsc.xml'); Name = 'project_syn_rsc.xml' },
    @{ Source = (Join-Path $outputPath 'impl\gwsynthesis\project_syn_resource.html'); Name = 'project_syn_resource.html' }
)) {
    if (-not (Test-Path -LiteralPath $artifact.Source -PathType Leaf)) { throw "Missing resource report: $($artifact.Source)" }
    Copy-Item -LiteralPath $artifact.Source -Destination (Join-Path $releaseDir $artifact.Name) -Force
}
Write-Output "Generated Gowin IDE project: $gprjPath (top: $($topMatch.Groups[1].Value), files: $($projectFiles.Count))"
Write-Output "Versioned release artifacts: $releaseDir"





