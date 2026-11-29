function Get-ArtifactHash {
    param([string] $Path, [ValidateSet('SHA256','SHA1')] [string] $Algorithm = 'SHA256')
    $provider = if ($Algorithm -eq 'SHA1') { [Security.Cryptography.SHA1]::Create() } else { [Security.Cryptography.SHA256]::Create() }
    $inputFile = [IO.File]::OpenRead($Path)
    try {
        ([BitConverter]::ToString($provider.ComputeHash($inputFile))).Replace('-', '').ToLowerInvariant()
    } finally {
        $inputFile.Dispose()
        $provider.Dispose()
    }
}
