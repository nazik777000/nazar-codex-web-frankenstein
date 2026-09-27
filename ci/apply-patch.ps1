param([Parameter(Mandatory=$true)][string]$WorkDir,[Parameter(Mandatory=$true)][string]$PatchPath)
$ErrorActionPreference = "Stop"
$expectedPatchSha256 = "A75F5C05D716550EC912E53FA75FD5F954369BA5CA8BF2738C3267F42DF681F9"
$expectedBrokerOverlaySha256 = "B18A0DC555065CA7719CF2836D581EC5F40B5FDFF64F1668E2BCCAF259C3C98F"

$requestedPatchFull = if ([System.IO.Path]::IsPathRooted($PatchPath)) {
  [System.IO.Path]::GetFullPath($PatchPath)
} else {
  [System.IO.Path]::GetFullPath((Join-Path (Get-Location) $PatchPath))
}
$patchFull = $requestedPatchFull
$patchDir = Split-Path -Parent $requestedPatchFull
$brokerOverlay = Join-Path $patchDir "broker-eof-r5.patch"

if (-not (Test-Path -LiteralPath $patchFull)) {
  $payload = "$patchFull.gz.b64"
  if (-not (Test-Path -LiteralPath $payload)) {
    throw "Patch payload not found: $patchFull or $payload"
  }
  $generated = Join-Path $env:RUNNER_TEMP "nazar-runtime.patch"
  $b64 = [System.IO.File]::ReadAllText($payload).Trim()
  $compressed = [Convert]::FromBase64String($b64)
  $input = [System.IO.MemoryStream]::new($compressed)
  $gzip = [System.IO.Compression.GZipStream]::new($input, [System.IO.Compression.CompressionMode]::Decompress)
  $output = [System.IO.MemoryStream]::new()
  try {
    $gzip.CopyTo($output)
    [System.IO.File]::WriteAllBytes($generated, $output.ToArray())
  }
  finally {
    $gzip.Dispose(); $input.Dispose(); $output.Dispose()
  }
  $patchFull = $generated
  Write-Host "Decoded compressed runtime patch payload to $patchFull"
}

$actualPatchSha256 = (Get-FileHash -LiteralPath $patchFull -Algorithm SHA256).Hash
Write-Host "Runtime patch SHA256: $actualPatchSha256"
if ($actualPatchSha256 -ne $expectedPatchSha256) {
  throw "Runtime patch SHA256 mismatch: expected $expectedPatchSha256"
}
if (-not (Test-Path -LiteralPath $brokerOverlay)) {
  throw "Required broker overlay missing: $brokerOverlay"
}
$actualBrokerOverlaySha256 = (Get-FileHash -LiteralPath $brokerOverlay -Algorithm SHA256).Hash
Write-Host "Broker overlay SHA256: $actualBrokerOverlaySha256"
if ($actualBrokerOverlaySha256 -ne $expectedBrokerOverlaySha256) {
  throw "Broker overlay SHA256 mismatch: expected $expectedBrokerOverlaySha256"
}

Push-Location $WorkDir
try {
  $head = (git rev-parse HEAD).Trim()
  Write-Host "Pinned worktree HEAD: $head"
  if ($head -ne "2d73f626290a5062825bb595dabb89aaf88d16c5") {
    throw "Unexpected upstream commit: $head"
  }
  git apply --check --whitespace=error-all $patchFull
  if ($LASTEXITCODE -ne 0) { throw "git apply --check failed" }
  git apply --whitespace=error-all $patchFull
  if ($LASTEXITCODE -ne 0) { throw "git apply failed" }

  git apply --check --whitespace=error-all $brokerOverlay
  if ($LASTEXITCODE -ne 0) { throw "broker overlay git apply --check failed" }
  git apply --whitespace=error-all $brokerOverlay
  if ($LASTEXITCODE -ne 0) { throw "broker overlay git apply failed" }

  git diff --check
  if ($LASTEXITCODE -ne 0) { throw "git diff --check failed" }
  Write-Host "Applied Nazar runtime patch + broker EOF overlay cleanly."
  git diff --stat
}
finally { Pop-Location }
