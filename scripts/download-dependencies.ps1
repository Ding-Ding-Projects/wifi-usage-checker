param([switch] $RequirePortable)
. (Join-Path $PSScriptRoot 'artifact-hash.ps1')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../dependencies.json') -Raw | ConvertFrom-Json
$minVersion = [version] $manifest.git.minimum
$tools = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'WiFiUsageChecker/tools'
$destination = Join-Path $tools ('git-' + $manifest.git.version)
$portableGit = Join-Path $destination 'cmd/git.exe'

function Get-GitVersion {
    param([string] $Path)
    if (-not $Path -or -not [IO.File]::Exists($Path)) { return }
    $identifier = & $Path --version
    if ($LASTEXITCODE -eq 0 -and $identifier -match '^git version (\d+\.\d+\.\d+)') {
        [version] $Matches[1]
    }
}

function Find-Git {
    $managed = Get-GitVersion $portableGit
    if ($managed -and $managed -ge $minVersion) { Write-Host "Using portable Git $managed."; return $true }
    if ($RequirePortable) { return $false }
    $installed = Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($installed) {
        $version = Get-GitVersion $installed.Source
        if ($version -and $version -ge $minVersion) { Write-Host "Using installed Git $version."; return $true }
    }
    return $false
}

if (Find-Git) { exit 0 }
$arch = $env:PROCESSOR_ARCHITEW6432
if (-not $arch) { $arch = $env:PROCESSOR_ARCHITECTURE }
$asset = $manifest.git.assets.PSObject.Properties[$arch].Value
if (-not $asset) { throw "No pinned Git package is available for $arch." }

[void] [IO.Directory]::CreateDirectory($tools)
$mutex = [Threading.Mutex]::new($false, 'Local\WiFiUsageChecker-Dependency-' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
$entered = $false
$stage = Join-Path $tools ('acquire-' + [Guid]::NewGuid().ToString('N'))
try {
    try { $entered = $mutex.WaitOne([TimeSpan]::FromMinutes(2)) }
    catch [Threading.AbandonedMutexException] { $entered = $true }
    if (-not $entered) { throw 'Another dependency acquisition is still running.' }
    if (Find-Git) { exit 0 }
    if ([IO.Directory]::Exists($destination)) { throw 'The managed Git folder exists but failed validation. Its contents have been preserved.' }

    [void] [IO.Directory]::CreateDirectory($stage)
    $archive = Join-Path $stage $asset.file
    $payload = Join-Path $stage 'payload'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Write-Host "Downloading pinned Git $($manifest.git.version) for $arch."
    Invoke-WebRequest -Uri ($manifest.git.baseUrl + $asset.file) -UseBasicParsing -TimeoutSec 120 -OutFile $archive
    if ((Get-ArtifactHash $archive) -ne $asset.sha256) { throw 'Git archive SHA-256 verification failed.' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($archive, $payload)
    $stagedVersion = Get-GitVersion (Join-Path $payload 'cmd/git.exe')
    if (-not $stagedVersion -or $stagedVersion -ne [version] '2.55.0') { throw 'The verified archive did not contain the expected Git executable.' }
    [IO.Directory]::Move($payload, $destination)
    if (-not (Find-Git)) { throw 'The managed Git executable failed readback.' }
} finally {
    if ($entered) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
    $resolved = [IO.Path]::GetFullPath($stage)
    if ([IO.Directory]::Exists($resolved) -and
        [IO.Path]::GetDirectoryName($resolved) -eq [IO.Path]::GetFullPath($tools) -and
        [IO.Path]::GetFileName($resolved) -match '^acquire-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
