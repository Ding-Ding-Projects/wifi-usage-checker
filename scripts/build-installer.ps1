$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'artifact-hash.ps1')
$project = Split-Path -Parent $PSScriptRoot
$launcher = Join-Path $project 'out/launcher'
$product = Get-Content -LiteralPath (Join-Path $project 'product.json') -Raw | ConvertFrom-Json
$receipt = Get-Content -LiteralPath (Join-Path $launcher 'build-provenance.json') -Raw | ConvertFrom-Json
$exe = Join-Path $launcher 'WiFiUsageChecker.exe'
if ($receipt.version -ne $product.version -or $receipt.sha256 -ne (Get-ArtifactHash $exe)) {
    throw 'The compiled launcher does not match its build receipt.'
}
if ($receipt.revision -notmatch '^[0-9a-f]{40}$') {
    throw 'Commit the source, then rebuild before creating a source-bound installer.'
}

& (Join-Path $PSScriptRoot 'download-dependencies.ps1') -RequirePortable
if ($LASTEXITCODE -ne 0) { throw 'Could not acquire the bundled Git package.' }
$dependency = Get-Content -LiteralPath (Join-Path $project 'dependencies.json') -Raw | ConvertFrom-Json
$gitBundle = Join-Path $env:LOCALAPPDATA ('WiFiUsageChecker/tools/git-' + $dependency.git.version)
if (-not [IO.File]::Exists((Join-Path $gitBundle 'cmd/git.exe'))) { throw 'The bundled Git package is missing.' }

$stage = Join-Path $project ('out/installer-' + [Guid]::NewGuid().ToString('N'))
[void] [IO.Directory]::CreateDirectory($stage)
$release = Join-Path $stage 'release'
[void] [IO.Directory]::CreateDirectory($release)
$vendor = Join-Path $stage 'vendor'
$vendorPackage = Join-Path $stage 'squirrel.windows.2.0.1.nupkg'
$expected = '923e18abb4fd50b5a4878a39dbcd042ed3f7eb68fc0f82c0955cd5380c921ac7'
$cache = Join-Path $env:USERPROFILE '.nuget/packages/squirrel.windows/2.0.1/squirrel.windows.2.0.1.nupkg'
if ([IO.File]::Exists($cache) -and (Get-ArtifactHash $cache) -eq $expected) {
    Copy-Item -LiteralPath $cache -Destination $vendorPackage
} else {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 -Uri 'https://api.nuget.org/v3-flatcontainer/squirrel.windows/2.0.1/squirrel.windows.2.0.1.nupkg' -OutFile $vendorPackage
}
if ((Get-ArtifactHash $vendorPackage) -ne $expected) { throw 'Squirrel.Windows archive did not match its SHA-256 pin.' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory($vendorPackage, $vendor)

function Add-Part {
    param($Package, [string] $Path, [string] $ContentType, [byte[]] $Bytes)
    $uri = [IO.Packaging.PackUriHelper]::CreatePartUri([uri]::new($Path, [UriKind]::Relative))
    $part = $Package.CreatePart($uri, $ContentType, [IO.Packaging.CompressionOption]::Normal)
    $stream = $part.GetStream()
    try { $stream.Write($Bytes, 0, $Bytes.Length) } finally { $stream.Dispose() }
    $uri
}

Add-Type -AssemblyName WindowsBase
$manifest = @"
<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://schemas.microsoft.com/packaging/2013/05/nuspec.xsd">
  <metadata>
    <id>$($product.id)</id>
    <version>$($product.version)</version>
    <authors>Ding Ding Projects</authors>
    <owners>Ding Ding Projects</owners>
    <title>Wi-Fi Usage Checker</title>
    <description>Record recent Wi-Fi usage with local hourly history.</description>
    <projectUrl>https://github.com/Ding-Ding-Projects/wifi-usage-checker</projectUrl>
    <requireLicenseAcceptance>false</requireLicenseAcceptance>
  </metadata>
</package>
"@
$packagePath = Join-Path $stage ($product.id + '.' + $product.version + '.nupkg')
$package = [IO.Packaging.Package]::Open($packagePath, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite)
try {
    $nuspec = Add-Part $package ($product.id + '.nuspec') 'text/xml' ([Text.Encoding]::UTF8.GetBytes($manifest))
    [void] $package.CreateRelationship($nuspec, [IO.Packaging.TargetMode]::Internal, 'http://schemas.microsoft.com/packaging/2010/07/manifest')
    foreach ($file in @('WiFiUsageChecker.exe','WifiUsageChecker.ps1','build-provenance.json')) {
        [void] (Add-Part $package ('lib/net45/' + $file) 'application/octet-stream' ([IO.File]::ReadAllBytes((Join-Path $launcher $file))))
    }
    foreach ($file in Get-ChildItem -LiteralPath $gitBundle -Recurse -File) {
        $relative = $file.FullName.Substring($gitBundle.Length + 1) -replace '\\', '/'
        [void] (Add-Part $package ('lib/net45/git/' + $relative) 'application/octet-stream' ([IO.File]::ReadAllBytes($file.FullName)))
    }
} finally {
    $package.Close()
}
$squirrel = Join-Path $vendor 'tools/Squirrel.com'
$bootstrap = Join-Path $vendor 'tools/Setup.exe'
if (-not [IO.File]::Exists($squirrel) -or -not [IO.File]::Exists($bootstrap)) { throw 'The verified Squirrel.Windows tools are incomplete.' }
Push-Location (Split-Path -Parent $squirrel)
try {
    & $squirrel --releasify $packagePath "--releaseDir=$release" "--bootstrapperExe=$bootstrap" --no-msi --no-delta
    if ($LASTEXITCODE -ne 0) { throw 'Squirrel.Windows releasify failed.' }
} finally { Pop-Location }

$setup = Join-Path $release 'Setup.exe'
$index = Join-Path $release 'RELEASES'
$full = Join-Path $release ($product.id + '-' + $product.version + '-full.nupkg')
foreach ($output in @($setup,$index,$full)) {
    if (-not [IO.File]::Exists($output)) { throw "Missing installer output: $output" }
}
$entry = (Get-Content -LiteralPath $index -Raw).Trim()
$pattern = '^(?<sha>[a-fA-F0-9]{40}) ' + [regex]::Escape([IO.Path]::GetFileName($full)) + ' (?<size>[0-9]+)$'
if ($entry -notmatch $pattern -or $Matches.sha -ne (Get-ArtifactHash $full SHA1) -or [long] $Matches.size -ne (Get-Item -LiteralPath $full).Length) {
    throw 'RELEASES does not match the full package.'
}
$securityModule = Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Security/Microsoft.PowerShell.Security.psd1'
Import-Module -Name $securityModule -ErrorAction Stop
if ((Microsoft.PowerShell.Security\Get-AuthenticodeSignature -FilePath $setup).Status -ne 'NotSigned') { throw 'The installer did not report unsigned status.' }
$zip = [IO.Compression.ZipFile]::OpenRead($full)
try {
    foreach ($required in @('lib/net45/WiFiUsageChecker.exe','lib/net45/WifiUsageChecker.ps1','lib/net45/build-provenance.json','lib/net45/git/cmd/git.exe')) {
        if (-not $zip.GetEntry($required)) { throw "Missing packaged file: $required" }
    }
} finally { $zip.Dispose() }
foreach ($output in @($setup,$index,$full)) {
    Write-Host "$output | SHA-256 $(Get-ArtifactHash $output)"
}
Write-Host "Source revision: $($receipt.revision)"
Write-Host 'Installer is unsigned. Installation and updater runtime verification are separate.'
