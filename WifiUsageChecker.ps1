[CmdletBinding()]
param(
    [ValidateSet('Current','Record','Run','History','Report','Status','Health','InstallStartup','Stop','RemoveStartup')]
    [string] $Mode = 'Current',
    [ValidateRange(1,60)]
    [int] $Minutes = 10,
    [switch] $Json,
    [switch] $Csv,
    [string] $FromUtc,
    [string] $ToUtc
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$script:DataRoot = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'WiFiUsageChecker'
$script:HistoryRoot = Join-Path $script:DataRoot 'history'
$script:StatusFile = Join-Path $script:DataRoot 'worker-status.json'
$script:StopFile = Join-Path $script:DataRoot 'stop.request'

function Get-WifiUsage {
    param([DateTimeOffset] $Start, [DateTimeOffset] $End)

    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $network = [Windows.Networking.Connectivity.NetworkInformation,Windows.Networking.Connectivity,ContentType=WindowsRuntime]
    $attribution = [Windows.Networking.Connectivity.AttributedNetworkUsage,Windows.Networking.Connectivity,ContentType=WindowsRuntime]
    $state = [Windows.Networking.Connectivity.NetworkUsageStates,Windows.Networking.Connectivity,ContentType=WindowsRuntime]::new()
    $type = [System.Collections.Generic.IReadOnlyList[object]].GetGenericTypeDefinition().MakeGenericType($attribution)
    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
            $_.GetParameters()[0].ParameterType.Name.StartsWith('IAsyncOperation')
    } | Select-Object -First 1
    $profile = $network::GetInternetConnectionProfile()
    if ($null -eq $profile -or -not $profile.IsWlanConnectionProfile) {
        $active = @($network::GetConnectionProfiles() | Where-Object {
            $_.IsWlanConnectionProfile -and $_.GetNetworkConnectivityLevel() -ne 'None'
        })
        if ($active.Count -ne 1) { throw 'Exactly one active Wi-Fi profile is required for attribution.' }
        $profile = $active[0]
    }

    $operation = $profile.GetAttributedNetworkUsageAsync($Start, $End, $state)
    $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
    if (-not $task.Wait([TimeSpan]::FromSeconds(20))) {
        ([Windows.Foundation.IAsyncInfo,Windows.Foundation,ContentType=WindowsRuntime] $operation).Cancel()
        throw 'Wi-Fi usage accounting did not answer within 20 seconds.'
    }
    $rows = @(foreach ($item in $task.GetAwaiter().GetResult()) {
        $name = ([string] $item.AttributionId -split '[\\/]')[-1].Trim()
        if (-not $name) { $name = '(unattributed)' }
        [pscustomobject] @{ Application = $name; DownloadBytes = [long] $item.BytesReceived; UploadBytes = [long] $item.BytesSent }
    })
    $groups = foreach ($group in $rows | Group-Object Application) {
        $down = [long] ($group.Group | Measure-Object DownloadBytes -Sum).Sum
        $up = [long] ($group.Group | Measure-Object UploadBytes -Sum).Sum
        if ($down -or $up) {
            [pscustomobject] @{ Application = $group.Name; DownloadBytes = $down; UploadBytes = $up; TotalBytes = $down + $up }
        }
    }
    [pscustomobject] @{
        SchemaVersion = 1
        Source = 'Windows Wi-Fi attribution'
        CollectedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
        StartUtc = $Start.ToUniversalTime().ToString('o')
        EndUtc = $End.ToUniversalTime().ToString('o')
        RecordCount = $rows.Count
        Applications = @($groups | Sort-Object -Property @{Expression='TotalBytes';Descending=$true}, 'Application')
    }
}

function Write-JsonFile {
    param([string] $Path, $Value)
    $dir = Split-Path -Parent $Path
    [void] [IO.Directory]::CreateDirectory($dir)
    $temporary = Join-Path $dir ([Guid]::NewGuid().ToString('N') + '.tmp')
    $backup = $temporary + '.old'
    try {
        $content = ($Value | ConvertTo-Json -Depth 6) + [Environment]::NewLine
        [IO.File]::WriteAllText($temporary, $content, [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, $backup) }
        else { [IO.File]::Move($temporary, $Path) }
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
        if ([IO.File]::Exists($backup)) { [IO.File]::Delete($backup) }
    }
}

function Get-Git {
    $packaged = Join-Path $PSScriptRoot 'git/cmd/git.exe'
    if ([IO.File]::Exists($packaged)) { return $packaged }
    $portable = Join-Path $script:DataRoot 'tools/git-2.55.0.3/cmd/git.exe'
    if ([IO.File]::Exists($portable)) { return $portable }
    (Get-Command git.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
}

function Invoke-HistoryGit {
    param([string[]] $Arguments)
    $git = Get-Git
    $output = & $git -C $script:HistoryRoot -c core.hooksPath=.git/wifi-usage-no-hooks @Arguments
    if ($LASTEXITCODE -ne 0) { throw ('Local history command failed: git ' + $Arguments[0]) }
    $output
}

function Initialize-History {
    [void] [IO.Directory]::CreateDirectory($script:HistoryRoot)
    if (-not (Test-Path -LiteralPath (Join-Path $script:HistoryRoot '.git') -PathType Container)) {
        if (@(Get-ChildItem -LiteralPath $script:HistoryRoot -Force).Count -ne 0) {
            throw 'The local history folder contains other files and will not be adopted.'
        }
        Invoke-HistoryGit @('init','--initial-branch=main') | Out-Null
        Invoke-HistoryGit @('config','--local','wifiUsageChecker.localHistory','true')
        Invoke-HistoryGit @('config','--local','user.name','Wi-Fi Usage Checker')
        Invoke-HistoryGit @('config','--local','user.email','wifi-usage-checker@localhost')
    }
    if ((Invoke-HistoryGit @('config','--local','--get','wifiUsageChecker.localHistory')) -ne 'true') {
        throw 'This repository is not owned by Wi-Fi Usage Checker.'
    }
    if (@(Invoke-HistoryGit @('remote')).Count -ne 0) {
        throw 'Traffic history is local only. Remove its remote before recording.'
    }
}

function Get-ClosedHour {
    param([DateTimeOffset] $Now)
    $settled = $Now.ToUniversalTime().AddMinutes(-5)
    $end = [DateTimeOffset]::new($settled.Year, $settled.Month, $settled.Day, $settled.Hour, 0, 0, [TimeSpan]::Zero)
    [pscustomobject] @{ Start = $end.AddHours(-1); End = $end }
}

function Save-HourlySample {
    $range = Get-ClosedHour ([DateTimeOffset]::UtcNow)
    $hour = $range.Start.ToString('yyyy-MM-ddTHH', [Globalization.CultureInfo]::InvariantCulture)
    $day = $range.Start.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $relative = "samples/$day/$hour.json"
    $samplePath = Join-Path $script:HistoryRoot $relative
    $git = Get-Git
    $existing = & $git -C $script:HistoryRoot rev-parse --verify --quiet "HEAD:$relative"
    if ($LASTEXITCODE -eq 0 -and $existing) { return [pscustomobject] @{ State = 'AlreadyRecorded'; HourUtc = $hour } }

    if (-not (Test-Path -LiteralPath $samplePath -PathType Leaf)) {
        Write-JsonFile $samplePath (Get-WifiUsage $range.Start $range.End)
    }
    Invoke-HistoryGit @('add','--',$relative)
    Invoke-HistoryGit @('commit','--only','-m',"Record Wi-Fi usage for $hour UTC",'--',$relative) | Out-Null
    [pscustomobject] @{ State = 'Recorded'; HourUtc = $hour; Commit = Invoke-HistoryGit @('rev-parse','HEAD') }
}

function ConvertTo-ReportHour {
    param([string] $Value)

    $hour = [DateTimeOffset]::MinValue
    $format = "yyyy-MM-dd'T'HH':00:00Z'"
    $styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
    if (-not [DateTimeOffset]::TryParseExact($Value, $format, [Globalization.CultureInfo]::InvariantCulture, $styles, [ref] $hour)) {
        throw 'Use a whole UTC hour, for example 2026-11-29T05:00:00Z.'
    }
    $hour
}

function Get-HourlyReport {
    param([string] $From, [string] $To)

    $start = ConvertTo-ReportHour $From
    $end = ConvertTo-ReportHour $To
    $count = [int] ($end - $start).TotalHours
    if ($count -lt 1 -or $count -gt 168) { throw 'Choose a reporting window from one to 168 hours.' }
    if ($end -gt (Get-ClosedHour ([DateTimeOffset]::UtcNow)).End) {
        throw 'Choose a reporting window that ends at or before the latest settled hour.'
    }

    $revision = $null
    $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if (Test-Path -LiteralPath (Join-Path $script:HistoryRoot '.git') -PathType Container) {
        $git = Get-Git
        $revision = & $git -C $script:HistoryRoot rev-parse --verify --quiet HEAD
        if ($LASTEXITCODE -notin @(0,1)) { throw 'Cannot resolve the local history revision.' }
        if ($revision) {
            foreach ($path in @(Invoke-HistoryGit @('ls-tree','-r','--name-only',$revision,'--','samples'))) {
                [void] $paths.Add($path)
            }
        }
    }
    $totals = @{}
    $missing = [Collections.Generic.List[string]]::new()
    $format = "yyyy-MM-dd'T'HH:mm:ss'Z'"
    for ($hour = $start; $hour -lt $end; $hour = $hour.AddHours(1)) {
        $hourKey = $hour.ToString('yyyy-MM-ddTHH', [Globalization.CultureInfo]::InvariantCulture)
        $dayKey = $hour.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        $samplePath = "samples/$dayKey/$hourKey.json"
        if (-not $paths.Contains($samplePath)) {
            $missing.Add($hour.ToString($format, [Globalization.CultureInfo]::InvariantCulture))
            continue
        }

        $json = (Invoke-HistoryGit @('show', ('{0}:{1}' -f $revision, $samplePath))) -join [Environment]::NewLine
        $sample = $json | ConvertFrom-Json
        if ($sample.SchemaVersion -ne 1 -or [DateTimeOffset] $sample.StartUtc -ne $hour -or
            [DateTimeOffset] $sample.EndUtc -ne $hour.AddHours(1)) {
            throw "A committed sample has an invalid schema or hour: $hourKey"
        }

        foreach ($application in $sample.Applications) {
            $label = [string] $application.Application
            $down = $application.DownloadBytes
            $up = $application.UploadBytes
            if (-not $label -or $label -match '[\x00-\x1f\x7f]' -or
                ($down -isnot [int] -and $down -isnot [long]) -or ($up -isnot [int] -and $up -isnot [long]) -or
                $down -lt 0 -or $up -lt 0) {
                throw "A committed sample has an invalid application row: $hourKey"
            }
            if (-not $totals.ContainsKey($label)) {
                $totals[$label] = [pscustomobject] @{ Application = $label; DownloadBytes = [long] 0; UploadBytes = [long] 0; TotalBytes = [long] 0 }
            }
            $entry = $totals[$label]
            $entry.DownloadBytes = [long] ($entry.DownloadBytes + $down)
            $entry.UploadBytes = [long] ($entry.UploadBytes + $up)
            $entry.TotalBytes = [long] ($entry.DownloadBytes + $entry.UploadBytes)
        }
    }

    [pscustomobject] @{
        SchemaVersion = 1
        StartUtc = $From
        EndUtc = $To
        ExpectedHours = $count
        RecordedHours = $count - $missing.Count
        MissingHoursUtc = [string[]] $missing.ToArray()
        Applications = @($totals.Values | Sort-Object -Property @{Expression='TotalBytes';Descending=$true}, 'Application')
    }
}

function ConvertTo-HourlyReportCsv {
    param($Report)

    $rows = @(
        [pscustomobject] @{ Type='Period'; StartUtc=$Report.StartUtc; EndUtc=$Report.EndUtc; RecordedHours=$Report.RecordedHours; Application=''; DownloadBytes=''; UploadBytes=''; TotalBytes='' }
        foreach ($hour in $Report.MissingHoursUtc) {
            [pscustomobject] @{ Type='MissingHour'; StartUtc=$hour; EndUtc=''; RecordedHours=''; Application=''; DownloadBytes=''; UploadBytes=''; TotalBytes='' }
        }
        foreach ($app in $Report.Applications) {
            $label = if ($app.Application -match '^\s*[=+\-@]') { "'" + $app.Application } else { $app.Application }
            [pscustomobject] @{ Type='Application'; StartUtc=''; EndUtc=''; RecordedHours=''; Application=$label; DownloadBytes=$app.DownloadBytes; UploadBytes=$app.UploadBytes; TotalBytes=$app.TotalBytes }
        }
    )
    $rows | ConvertTo-Csv -NoTypeInformation
}

function Get-ShortcutPath {
    Join-Path ([Environment]::GetFolderPath('Startup')) 'Wi-Fi Usage Checker.lnk'
}

function Get-StartupCommand {
    $installed = Join-Path $script:DataRoot 'collector/WifiUsageChecker.ps1'
    [pscustomobject] @{
        Script = $installed
        Executable = Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
        Arguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -File "' + $installed + '" -Mode Run'
    }
}

function Get-Shortcut {
    $shell = New-Object -ComObject WScript.Shell
    $shell.CreateShortcut((Get-ShortcutPath))
}

function Assert-ShortcutOwnership {
    param($Shortcut, $Command)
    if ($Shortcut.TargetPath -ne $Command.Executable -or $Shortcut.Arguments -ne $Command.Arguments) {
        throw 'An existing startup shortcut has this name and will be preserved.'
    }
}

function Get-StartupRegistration {
    try {
        if (-not (Test-Path -LiteralPath (Get-ShortcutPath) -PathType Leaf)) { return 'NotRegistered' }
        $shortcut = Get-Shortcut
        $command = Get-StartupCommand
        if ($shortcut.TargetPath -eq $command.Executable -and $shortcut.Arguments -eq $command.Arguments) {
            return 'Registered'
        }
        'DifferentTarget'
    } catch {
        'VerificationUnavailable'
    }
}

function Get-CollectorProcessVerification {
    param([int] $ProcessId, [DateTimeOffset] $Heartbeat)

    try {
        $process = Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction Stop
        if ($null -eq $process) { return 'Absent' }
        if (-not $process.ExecutablePath -or -not $process.CommandLine -or -not $process.CreationDate) {
            return 'VerificationUnavailable'
        }
        $command = Get-StartupCommand
        $arguments = '(?:^|\s)-File\s+"' + [regex]::Escape($command.Script) + '"\s+-Mode\s+Run(?:\s|$)'
        if ($process.ExecutablePath -ne $command.Executable -or $process.CommandLine -notmatch $arguments -or
            [DateTimeOffset] $process.CreationDate -gt $Heartbeat) {
            return 'DifferentProcess'
        }
        'Matched'
    } catch {
        'VerificationUnavailable'
    }
}

function Get-CollectorHealth {
    param([DateTimeOffset] $Now = [DateTimeOffset]::UtcNow)

    $health = [ordered] @{
        SchemaVersion = 1
        ObservedAtUtc = $Now.ToUniversalTime().ToString('o')
        Startup = Get-StartupRegistration
        Worker = 'NoHeartbeat'
        ReportingState = $null
        ProcessVerification = 'NotChecked'
        HeartbeatUtc = $null
        LastRecordedHourUtc = $null
    }
    if (-not (Test-Path -LiteralPath $script:StatusFile -PathType Leaf)) { return [pscustomobject] $health }

    try {
        $saved = Get-Content -LiteralPath $script:StatusFile -Raw | ConvertFrom-Json
        $heartbeat = [DateTimeOffset] $saved.CheckedAtUtc
        $processId = 0
        if ($saved.State -notin @('Ready','Unavailable','Stopped') -or
            -not [int]::TryParse([string] $saved.ProcessId, [ref] $processId) -or $processId -le 0 -or
            $heartbeat -eq [DateTimeOffset]::MinValue -or $heartbeat -gt $Now.AddSeconds(5)) {
            throw 'Invalid saved heartbeat.'
        }
    } catch {
        $health.Worker = 'InvalidHeartbeat'
        return [pscustomobject] $health
    }

    $health.ReportingState = $saved.State
    $health.HeartbeatUtc = $heartbeat.ToUniversalTime().ToString('o')
    if ($saved.PSObject.Properties['LastSample'] -and $saved.LastSample -and
        $saved.LastSample.PSObject.Properties['HourUtc'] -and
        $saved.LastSample.HourUtc -match '^\d{4}-\d{2}-\d{2}T\d{2}$') {
        $health.LastRecordedHourUtc = $saved.LastSample.HourUtc
    }

    if ($saved.State -eq 'Stopped') {
        $health.Worker = 'Stopped'
    } else {
        $health.ProcessVerification = Get-CollectorProcessVerification $processId $heartbeat
        $health.Worker = switch ($health.ProcessVerification) {
            'Matched' { if (($Now - $heartbeat).TotalSeconds -gt 150) { 'HeartbeatStale' } else { 'Running' } }
            'Absent' { 'NotRunning' }
            'DifferentProcess' { 'NotRunning' }
            default { 'VerificationUnavailable' }
        }
    }
    [pscustomobject] $health
}

function New-CollectorMutex {
    [Threading.Mutex]::new($false, 'Local\WiFiUsageChecker-' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
}

function Enter-Collector {
    param([Threading.Mutex] $Mutex)
    try { $Mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $true }
}

function Run-Collector {
    param([switch] $Once)
    $mutex = New-CollectorMutex
    $entered = $false
    try {
        $entered = Enter-Collector $mutex
        if (-not $entered) {
            if ($Once) { throw 'The background collector already owns the local history.' }
            return
        }
        [void] [IO.Directory]::CreateDirectory($script:DataRoot)
        if ([IO.File]::Exists($script:StopFile)) { [IO.File]::Delete($script:StopFile) }
        do {
            try {
                Initialize-History
                $sample = Save-HourlySample
                Write-JsonFile $script:StatusFile ([ordered] @{
                    State = 'Ready'; ProcessId = $PID; CheckedAtUtc = [DateTimeOffset]::UtcNow.ToString('o'); LastSample = $sample
                })
                if ($Once) { $sample }
            } catch {
                Write-JsonFile $script:StatusFile ([ordered] @{
                    State = 'Unavailable'; ProcessId = $PID; CheckedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
                    Detail = $_.Exception.GetBaseException().Message
                })
                if ($Once) { throw }
            }
            if (-not $Once) {
                for ($second = 0; $second -lt 60 -and -not [IO.File]::Exists($script:StopFile); $second++) {
                    Start-Sleep -Seconds 1
                }
            }
        } until ($Once -or [IO.File]::Exists($script:StopFile))
        if (-not $Once) {
            Write-JsonFile $script:StatusFile ([ordered] @{
                State = 'Stopped'; ProcessId = $PID; CheckedAtUtc = [DateTimeOffset]::UtcNow.ToString('o')
            })
        }
    } finally {
        if ($entered) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Install-Collector {
    $source = $PSCommandPath
    $command = Get-StartupCommand
    $link = Get-ShortcutPath
    $shortcut = Get-Shortcut
    if (Test-Path -LiteralPath $link) { Assert-ShortcutOwnership $shortcut $command }

    $mutex = New-CollectorMutex
    try {
        if ($entered = Enter-Collector $mutex) {
            try {
                [void] [IO.Directory]::CreateDirectory((Split-Path -Parent $command.Script))
                $packagedGit = Join-Path $PSScriptRoot 'git'
                $portableGit = Join-Path $script:DataRoot 'tools/git-2.55.0.3'
                if ([IO.File]::Exists((Join-Path $packagedGit 'cmd/git.exe')) -and -not [IO.Directory]::Exists($portableGit)) {
                    $tools = Split-Path -Parent $portableGit
                    [void] [IO.Directory]::CreateDirectory($tools)
                    $gitStage = Join-Path $tools ('install-' + [Guid]::NewGuid().ToString('N'))
                    Copy-Item -LiteralPath $packagedGit -Destination $gitStage -Recurse
                    [IO.Directory]::Move($gitStage, $portableGit)
                }
                if ($source -ne $command.Script) { Copy-Item -LiteralPath $source -Destination $command.Script }
            } finally { $mutex.ReleaseMutex() }
        } else {
            if (-not [IO.File]::Exists($command.Script) -or
                (Get-FileHash -LiteralPath $command.Script).Hash -ne (Get-FileHash -LiteralPath $source).Hash) {
                throw 'Stop the previous collector before replacing it.'
            }
        }
    } finally { $mutex.Dispose() }

    $shortcut.TargetPath = $command.Executable
    $shortcut.Arguments = $command.Arguments
    $shortcut.WorkingDirectory = $script:DataRoot
    $shortcut.Description = 'Record per-application Wi-Fi usage in a local Git repository'
    $shortcut.Save()
    Assert-ShortcutOwnership (Get-Shortcut) $command
    if ($entered) {
        $worker = Start-Process -FilePath $command.Executable -ArgumentList $command.Arguments -WindowStyle Hidden -PassThru
        $limit = [DateTimeOffset]::UtcNow.AddSeconds(35)
        do {
            Start-Sleep -Milliseconds 300
            if ($worker.HasExited) { throw 'The collector exited before it became ready.' }
            if (-not [IO.File]::Exists($script:StatusFile)) { continue }
            $status = Get-Content -LiteralPath $script:StatusFile -Raw | ConvertFrom-Json
            if ($status.ProcessId -ne $worker.Id) { continue }
            if ($status.State -eq 'Unavailable') { throw ('The collector started but could not sample Wi-Fi: ' + $status.Detail) }
            if ($status.State -eq 'Ready') {
                return [pscustomobject] @{ Startup = $link; ProcessId = $worker.Id; History = $script:HistoryRoot }
            }
        } while ([DateTimeOffset]::UtcNow -lt $limit)
        throw 'The collector did not confirm readiness within 35 seconds.'
    } else {
        [pscustomobject] @{ Startup = $link; ProcessId = $null; History = $script:HistoryRoot }
    }
}

if ($MyInvocation.InvocationName -eq '.') { return }

if (($Json -and $Csv) -or ($Mode -ne 'Report' -and ($Csv -or $FromUtc -or $ToUtc))) {
    throw 'Select one output format and use report dates only with Report.'
}

switch ($Mode) {
    'Current' {
        $now = [DateTimeOffset]::UtcNow
        $data = Get-WifiUsage $now.AddMinutes(-$Minutes) $now
        if ($Json) { $data | ConvertTo-Json -Depth 6 }
        else {
            Write-Output ('Recorded Wi-Fi use for the last {0} minutes. Accounting can lag.' -f $Minutes)
            $data.Applications | Format-Table Application,DownloadBytes,UploadBytes,TotalBytes -AutoSize
        }
    }
    'Record' { Run-Collector -Once }
    'Run' { Run-Collector }
    'History' {
        if (-not (Test-Path -LiteralPath (Join-Path $script:HistoryRoot '.git'))) { throw 'No local history exists yet.' }
        Invoke-HistoryGit @('log','-24','--format=%h %s','--','samples')
    }
    'Report' {
        $report = Get-HourlyReport $FromUtc $ToUtc
        if ($Json) { $report | ConvertTo-Json -Depth 5 }
        elseif ($Csv) { ConvertTo-HourlyReportCsv $report }
        else {
            Write-Output ('Recorded {0} of {1} hours from {2} to {3}.' -f $report.RecordedHours,$report.ExpectedHours,$report.StartUtc,$report.EndUtc)
            if ($report.MissingHoursUtc.Count) { Write-Output ('Missing UTC hours: ' + ($report.MissingHoursUtc -join ', ')) }
            $report.Applications | Format-Table Application,DownloadBytes,UploadBytes,TotalBytes -AutoSize
        }
    }
    'Health' { Get-CollectorHealth | ConvertTo-Json -Depth 3 }
    'Status' {
        if (-not [IO.File]::Exists($script:StatusFile)) { throw 'The collector has not written a status yet.' }
        Get-Content -LiteralPath $script:StatusFile -Raw
    }
    'InstallStartup' { Install-Collector }
    'Stop' {
        if (-not [IO.Directory]::Exists($script:DataRoot)) { throw 'The collector is not installed.' }
        [IO.File]::WriteAllText($script:StopFile, '')
        Write-Output 'Stop requested. The startup shortcut remains installed.'
    }
    'RemoveStartup' {
        $link = Get-ShortcutPath
        if (Test-Path -LiteralPath $link) {
            Assert-ShortcutOwnership (Get-Shortcut) (Get-StartupCommand)
            [IO.File]::Delete($link)
        }
        if ([IO.Directory]::Exists($script:DataRoot)) { [IO.File]::WriteAllText($script:StopFile, '') }
        Write-Output 'Startup disabled. Local traffic history is preserved.'
    }
}
