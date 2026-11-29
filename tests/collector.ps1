$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../WifiUsageChecker.ps1')

function Assert-Collector {
    param([bool] $Condition, [string] $Message)
    if (-not $Condition) { throw $Message }
}

$root = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$disposable = Join-Path $root ('wifi-checker-test-' + [Guid]::NewGuid().ToString('N'))
$script:HistoryRoot = Join-Path $disposable 'history'
$script:Reads = 0
function Get-WifiUsage {
    param([DateTimeOffset] $Start, [DateTimeOffset] $End)
    $script:Reads++
    [pscustomobject] @{ StartUtc = $Start.ToString('o'); EndUtc = $End.ToString('o'); Applications = @() }
}

try {
    $a = Get-ClosedHour ([DateTimeOffset]::Parse('2026-11-29T01:04:59-05:00'))
    $b = Get-ClosedHour ([DateTimeOffset]::Parse('2026-11-29T01:05:00-05:00'))
    Assert-Collector ($a.Start.UtcDateTime.Hour -eq 4 -and $b.Start.UtcDateTime.Hour -eq 5) 'Closed-hour UTC boundary is wrong.'

    Initialize-History
    $other = Join-Path $script:HistoryRoot 'unrelated.txt'
    [IO.File]::WriteAllText($other, 'Keep this change staged.')
    Invoke-HistoryGit @('add','--','unrelated.txt')
    $first = Save-HourlySample
    $second = Save-HourlySample
    Assert-Collector ($first.State -eq 'Recorded' -and $second.State -eq 'AlreadyRecorded' -and $script:Reads -eq 1) 'Expected one sample and one commit for a completed hour.'
    Assert-Collector ((Invoke-HistoryGit @('rev-list','--count','HEAD')) -eq '1') 'Expected exactly one hourly commit.'
    Assert-Collector ((Invoke-HistoryGit @('diff','--cached','--name-only')) -eq 'unrelated.txt') 'The unrelated staged file must stay staged.'
    Assert-Collector ((Invoke-HistoryGit @('show','--name-only','--format=','HEAD')) -match '^samples/.+\.json$') 'The commit must contain only its hourly report.'
    $status = Join-Path $disposable 'status.json'
    Write-JsonFile $status @{ State = 'First' }
    Write-JsonFile $status @{ State = 'Second' }
    Assert-Collector ((Get-Content -LiteralPath $status -Raw | ConvertFrom-Json).State -eq 'Second') 'Status replacement did not keep the new data.'
    $reportDates = @('2024-09-01T05:00:00Z','2024-09-01T06:00:00Z','2024-09-01T07:00:00Z','2024-09-01T08:00:00Z')
    $syntheticApplications = @(
        [pscustomobject] @{ Rows = @([pscustomobject] @{ Application = 'sample.exe'; DownloadBytes = 12; UploadBytes = 5 }) }
        [pscustomobject] @{ Rows = @([pscustomobject] @{ Application = 'uncommitted.exe'; DownloadBytes = 100000; UploadBytes = 0 }) }
        [pscustomobject] @{ Rows = @(
            [pscustomobject] @{ Application = 'sample.exe'; DownloadBytes = 8; UploadBytes = 0 }
            [pscustomobject] @{ Application = '=sample'; DownloadBytes = 2; UploadBytes = 3 }
        ) }
        [pscustomobject] @{ Rows = @() }
    )
    $committedReportSamples = @()
    for ($i = 0; $i -lt $reportDates.Count; $i++) {
        $hour = ConvertTo-ReportHour $reportDates[$i]
        $reportPath = 'samples/2024-09-01/2024-09-01T0' + (5 + $i) + '.json'
        Write-JsonFile (Join-Path $script:HistoryRoot $reportPath) ([ordered] @{
            SchemaVersion = 1
            StartUtc = $hour.ToString('o')
            EndUtc = $hour.AddHours(1).ToString('o')
            Applications = $syntheticApplications[$i].Rows
        })
        if ($i -ne 1) { $committedReportSamples += $reportPath }
    }
    Invoke-HistoryGit (@('add','--') + $committedReportSamples)
    Invoke-HistoryGit (@('commit','--only','-m','Create synthetic report hours','--') + $committedReportSamples) | Out-Null

    $report = Get-HourlyReport '2024-09-01T05:00:00Z' '2024-09-01T09:00:00Z'
    Assert-Collector ($report.ExpectedHours -eq 4 -and $report.RecordedHours -eq 3) 'A committed zero and a missing hour have different meanings.'
    Assert-Collector ($report.MissingHoursUtc.Count -eq 1 -and $report.MissingHoursUtc[0] -eq '2024-09-01T06:00:00Z') 'Report must identify the exact missing committed hour.'
    Assert-Collector ($report.Applications.Count -eq 2 -and $report.Applications[0].Application -eq 'sample.exe') 'Report ignored an uncommitted row and ranked totals.'
    Assert-Collector ($report.Applications[0].DownloadBytes -eq 20 -and $report.Applications[0].UploadBytes -eq 5) 'Report must aggregate download and upload independently.'
    $csvRows = @(ConvertTo-HourlyReportCsv $report | ConvertFrom-Csv)
    Assert-Collector (@($csvRows | Where-Object Type -eq 'MissingHour').Count -eq 1) 'CSV must preserve missing-hour entries.'
    Assert-Collector (@($csvRows | Where-Object Application -eq "'=sample").Count -eq 1) 'CSV must neutralize spreadsheet formulas in application labels.'
    $rejected = $false
    try { Get-HourlyReport '2024-09-01T05:30:00Z' '2024-09-01T09:00:00Z' | Out-Null } catch { $rejected = $true }
    Assert-Collector $rejected 'Non-hour-aligned input must fail.'

    $script:StatusFile = Join-Path $disposable 'collector-heartbeat-fixture.json'
    $now = [DateTimeOffset]::new(2024,9,1,9,10,0,[TimeSpan]::Zero)
    $recorded = $now.AddSeconds(-20)
    $command = Get-StartupCommand
    $script:ProbeFails = $false
    $script:ProcessFixture = [pscustomobject] @{
        ExecutablePath = $command.Executable
        CommandLine = '"' + $command.Executable + '" ' + $command.Arguments
        CreationDate = $recorded.AddMinutes(-5)
    }
    function Get-StartupRegistration { 'Registered' }
    function Get-CimInstance {
        [CmdletBinding()]
        param([string] $ClassName, [string] $Filter)
        if ($script:ProbeFails) { throw 'Synthetic process lookup unavailable.' }
        if ($ClassName -eq 'Win32_Process' -and $Filter -eq 'ProcessId=9876') { $script:ProcessFixture }
    }

    $health = Get-CollectorHealth $now
    Assert-Collector ($health.Worker -eq 'NoHeartbeat' -and $health.Startup -eq 'Registered') 'Startup and heartbeat must remain independent.'
    $saved = [ordered] @{ State='Ready'; ProcessId=9876; CheckedAtUtc=$recorded.ToString('o'); LastSample=@{HourUtc='2024-09-01T08'} }
    Write-JsonFile $script:StatusFile $saved
    $health = Get-CollectorHealth $now
    Assert-Collector ($health.Worker -eq 'Running' -and $health.ProcessVerification -eq 'Matched' -and $health.LastRecordedHourUtc -eq '2024-09-01T08') 'Only the matching executable, arguments and current heartbeat establish a live worker.'
    Assert-Collector ((Get-CollectorHealth $now.AddMinutes(3)).Worker -eq 'HeartbeatStale') 'An old heartbeat must be labelled stale even if the process remains.'
    $script:ProcessFixture.CreationDate = $now
    $health = Get-CollectorHealth $now
    Assert-Collector ($health.Worker -eq 'NotRunning' -and $health.ProcessVerification -eq 'DifferentProcess') 'A recycled process ID must not verify the old heartbeat.'
    $script:ProbeFails = $true
    Assert-Collector ((Get-CollectorHealth $now).Worker -eq 'VerificationUnavailable') 'A failed lookup must preserve the unknown process state.'
    $saved.State = 'Stopped'
    Write-JsonFile $script:StatusFile $saved
    Assert-Collector ((Get-CollectorHealth $now).Worker -eq 'Stopped') 'A cooperative stop has its own state.'
    [IO.File]::WriteAllText($script:StatusFile, '{bad-heartbeat')
    Assert-Collector ((Get-CollectorHealth $now).Worker -eq 'InvalidHeartbeat') 'Malformed persisted state must fail closed.'

    Invoke-HistoryGit @('remote','add','example','https://example.invalid/history')
    $blocked = $false
    try { Initialize-History } catch { $blocked = $_.Exception.Message -like 'Traffic history is local only.*' }
    Assert-Collector $blocked 'The recorder must refuse a history with a remote configured.'
    Write-Host 'Collector checks passed (UTC hour boundaries, one commit, staged-file preservation, atomic status, local-only history, recorded-hour totals, safe CSV export and collector health).'
} finally {
    $verified = [IO.Path]::GetFullPath($disposable)
    if ($verified.StartsWith($root, [StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($verified) -match '^wifi-checker-test-[a-f0-9]{32}$' -and (Test-Path -LiteralPath $verified)) {
        Remove-Item -LiteralPath $verified -Recurse -Force
    }
}