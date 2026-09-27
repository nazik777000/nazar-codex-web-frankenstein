param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [Parameter(Mandatory=$true)][string]$PatchPath,
  [string]$ExpectedUpstream = "2d73f626290a5062825bb595dabb89aaf88d16c5",
  [string]$ExpectedPatchSha256 = "29AA198623FBC304D695D687384675F1C5EBF3F767D6CA2D13D5D78C993BE5C8"
)

$ErrorActionPreference = "Stop"
$resolvedWork = (Resolve-Path -LiteralPath $WorkDir).Path
$resolvedPatch = (Resolve-Path -LiteralPath $PatchPath).Path
$tempPatch = $null

$patchSha = (Get-FileHash -LiteralPath $resolvedPatch -Algorithm SHA256).Hash.ToUpperInvariant()
if ($patchSha -ne $ExpectedPatchSha256.ToUpperInvariant()) {
  throw "Patch SHA256 mismatch: expected $ExpectedPatchSha256, got $patchSha"
}
Write-Host "Patch SHA256 verified: $patchSha"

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

  Push-Location $resolvedWork
  try {
    $head=(git rev-parse HEAD).Trim()
    if ($LASTEXITCODE -ne 0) { throw "git rev-parse failed" }
    if ($head -ne $ExpectedUpstream) { throw "Wrong upstream HEAD: expected $ExpectedUpstream, got $head" }
    Write-Host "Upstream HEAD verified: $head"

    git apply --check --whitespace=error-all $resolvedPatch
    if ($LASTEXITCODE -ne 0) { throw "git apply --check failed" }
    git apply --whitespace=error-all $resolvedPatch
    if ($LASTEXITCODE -ne 0) { throw "git apply failed" }
    git diff --check
    if ($LASTEXITCODE -ne 0) { throw "git diff --check failed" }

    Write-Host "Applied Nazar runtime patch cleanly."
    git diff --stat
    Write-Host "Patch working-tree status:"
    git status --short
  }
  finally { Pop-Location }
}
finally {
  if ($tempPatch -and (Test-Path -LiteralPath $tempPatch)) { Remove-Item -LiteralPath $tempPatch -Force }
}
