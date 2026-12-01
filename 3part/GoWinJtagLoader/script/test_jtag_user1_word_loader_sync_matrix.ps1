[CmdletBinding()]
param([string]$OutputDir = 'build\jtag_user1_word_loader_sync_qualifier_matrix')

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$repoRoot = Split-Path -Parent $PSScriptRoot
$out = [IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDir))
$buildDir = Join-Path $out 'build'
$buildRelative = [IO.Path]::GetRelativePath($repoRoot, $buildDir)
$buildLog = Join-Path $out 'build.log'
$summaryPath = Join-Path $out 'summary.csv'
New-Item -ItemType Directory -Path $out -Force | Out-Null

& (Join-Path $PSScriptRoot 'test_jtag_user1_word_loader_sync.ps1') -OutputDir $buildRelative *> $buildLog
if ($LASTEXITCODE -ne 0) { throw "Base build/simulation failed; see $buildLog" }
$exe = Join-Path $buildDir 'verilator_obj\jtag_user1_word_loader_sync_tb.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw "Simulation executable missing: $exe" }

$results = [System.Collections.Generic.List[object]]::new()
foreach ($delayNs in 0..35) {
    $caseName = 'post_capture_delay_{0:D2}ns_last_bit_drop' -f $delayNs
    $log = Join-Path $out ($caseName + '.log')
    & $exe "+capture_delay_ns=$delayNs" '+capture_before=0' '+deassert_mode=1' *> $log
    $exitCode = $LASTEXITCODE
    $passMarker = Select-String -LiteralPath $log -Pattern '^PASS jtag_user1_word_loader_sync_tb:' -Quiet
    if ($exitCode -ne 0 -or -not $passMarker) {
        throw "Valid post-edge qualifier model failed at delay $delayNs ns; see $log"
    }
    $results.Add([pscustomobject]@{Model='post-edge, qualifier drops after last data edge'; DelayNs=$delayNs; Expected='PASS'; Actual='PASS'; Log=$caseName+'.log'})
}

$negativeCases = @(
    [pscustomobject]@{Name='qualifier_before_capture_edge'; DelayNs=1; CaptureBefore=1; DeassertMode=0},
    [pscustomobject]@{Name='qualifier_held_through_exit'; DelayNs=17; CaptureBefore=0; DeassertMode=2}
)
foreach ($case in $negativeCases) {
    $log = Join-Path $out ($case.Name + '.log')
    & $exe "+capture_delay_ns=$($case.DelayNs)" "+capture_before=$($case.CaptureBefore)" "+deassert_mode=$($case.DeassertMode)" *> $log
    $exitCode = $LASTEXITCODE
    $expectedFailure = Select-String -LiteralPath $log -Pattern 'scan shifted 34 bits; expected exactly 33' -Quiet
    if ($exitCode -eq 0 -or -not $expectedFailure) {
        throw "Negative control $($case.Name) did not fail for the expected 34-bit boundary error; see $log"
    }
    $results.Add([pscustomobject]@{Model=$case.Name; DelayNs=$case.DelayNs; Expected='34-bit rejection'; Actual='34-bit rejection'; Log=$case.Name+'.log'})
}

$results | Export-Csv -LiteralPath $summaryPath -NoTypeInformation -Encoding utf8
$results | Group-Object Expected | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Count }
"Summary: $summaryPath"
