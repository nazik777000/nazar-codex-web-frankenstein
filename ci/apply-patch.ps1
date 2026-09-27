param([Parameter(Mandatory=$true)][string]$WorkDir,[Parameter(Mandatory=$true)][string]$PatchPath)
$ErrorActionPreference = "Stop"
$resolvedPatch = (Resolve-Path -LiteralPath $PatchPath).Path
$tempPatch = $null
try {
  if ($resolvedPatch.EndsWith('.gz.b64', [StringComparison]::OrdinalIgnoreCase)) {
    $tempPatch = Join-Path $env:RUNNER_TEMP 'nazar-runtime.patch'
    $b64 = [System.IO.File]::ReadAllText($resolvedPatch).Trim()
    $compressed = [Convert]::FromBase64String($b64)
    $input = New-Object System.IO.MemoryStream(,$compressed)
    $gzip = New-Object System.IO.Compression.GZipStream($input,[System.IO.Compression.CompressionMode]::Decompress)
    $output = [System.IO.File]::Create($tempPatch)
    try { $gzip.CopyTo($output) }
    finally { $output.Dispose(); $gzip.Dispose(); $input.Dispose() }
    $resolvedPatch = $tempPatch
  }
  Push-Location $WorkDir
  try {
    $head=(git rev-parse HEAD).Trim()
    Write-Host "Upstream HEAD: $head"
    git apply --check --whitespace=error-all $resolvedPatch
    if ($LASTEXITCODE -ne 0) { throw "git apply --check failed" }
    git apply --whitespace=error-all $resolvedPatch
    if ($LASTEXITCODE -ne 0) { throw "git apply failed" }
    git diff --check
    if ($LASTEXITCODE -ne 0) { throw "git diff --check failed" }
    Write-Host "Applied Nazar runtime patch cleanly."
    git diff --stat
  }
  finally { Pop-Location }
}
finally {
  if ($tempPatch -and (Test-Path -LiteralPath $tempPatch)) { Remove-Item -LiteralPath $tempPatch -Force }
}
