$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'artifact-hash.ps1')
$project = Split-Path -Parent $PSScriptRoot
$product = Get-Content -LiteralPath (Join-Path $project 'product.json') -Raw | ConvertFrom-Json
if ($product.version -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid product version.' }

$git = Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $git) {
    $pinned = Get-Content -LiteralPath (Join-Path $project 'dependencies.json') -Raw | ConvertFrom-Json
    $gitPath = Join-Path $env:LOCALAPPDATA ('WiFiUsageChecker/tools/git-' + $pinned.git.version + '/cmd/git.exe')
} else {
    $gitPath = $git.Source
}
if (-not [IO.File]::Exists($gitPath)) { throw 'A verified Git executable was not found.' }

$revision = ''
$updatedAt = ''
$sourceStatus = & $gitPath -C $project status --porcelain --untracked-files=all
if ($LASTEXITCODE -ne 0) { throw 'Could not check the source state.' }
if (-not $sourceStatus) {
    $revision = (& $gitPath -C $project rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0 -or $revision -notmatch '^[0-9a-f]{40}$') { throw 'Could not read the source revision.' }
    $updatedAt = (& $gitPath -C $project show -s --format=%cI $revision).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the source revision time.' }
    $updatedAt = ([DateTimeOffset]::Parse($updatedAt)).ToUniversalTime().ToString('o')
}
$outputDir = Join-Path $project 'out/launcher'
[void] [IO.Directory]::CreateDirectory($outputDir)
$metadata = Join-Path $outputDir 'ProductBuild.cs'
@"
using System.Reflection;
[assembly: AssemblyTitle("Wi-Fi Usage Checker")]
[assembly: AssemblyProduct("Wi-Fi Usage Checker")]
[assembly: AssemblyCompany("Ding Ding Projects")]
[assembly: AssemblyVersion("$($product.version).0")]
[assembly: AssemblyFileVersion("$($product.version).0")]
internal static class ProductBuild {
    internal const string Version = "$($product.version)";
    internal const string Revision = "$revision";
    internal const string UpdatedAtUtc = "$updatedAt";
}
"@ | Set-Content -LiteralPath $metadata -Encoding UTF8
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework/v4.0.30319/csc.exe'
if (-not [IO.File]::Exists($compiler)) { throw 'The Windows .NET Framework C# compiler is unavailable.' }
$exe = Join-Path $outputDir 'WiFiUsageChecker.exe'
& $compiler /nologo /target:exe /platform:anycpu /optimize+ "/out:$exe" (Join-Path $project 'native/Program.cs') $metadata
if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($exe)) { throw 'The launcher build failed.' }
Copy-Item -LiteralPath (Join-Path $project 'WifiUsageChecker.ps1') -Destination $outputDir
$receipt = [ordered] @{ version=$product.version; revision=$revision; updatedAtUtc=$updatedAt; sha256=(Get-ArtifactHash $exe) }
$receipt | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $outputDir 'build-provenance.json') -Encoding ASCII
Write-Host "Built $exe"
Write-Host "SHA-256: $($receipt.sha256)"
if (-not $revision) { Write-Host 'This development build has no published source provenance.' }
