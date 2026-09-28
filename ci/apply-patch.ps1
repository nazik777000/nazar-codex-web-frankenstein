param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [Parameter(Mandatory=$true)][string]$PatchPath,
  [string]$ExpectedUpstream = "fa2d2c6c24926078b46eedb2186f69f2e8d548d7",
  [string]$ExpectedPatchSha256 = "27934991BAA3436E6FBE543A333C4A411D09194B3C00DB79FB84F842F4DAF101"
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

    # GPT Web 6.1.3 rewrote browser-worker/model-selection. Keep every other proven hardening
    # hunk from the old patch, then apply a small 6.1.3-native overlay for only those two files.
    $exclude = @(
      '--exclude=src/adapters/chatgpt-web/browser-worker.ts',
      '--exclude=src/adapters/chatgpt-web/model-selection.ts'
    )
    git apply --check --3way --whitespace=error-all @exclude $resolvedPatch
    if ($LASTEXITCODE -ne 0) { throw "git apply --check --3way failed outside rebased files" }
    git apply --3way --whitespace=error-all @exclude $resolvedPatch
    if ($LASTEXITCODE -ne 0) { throw "git apply --3way failed outside rebased files" }

    $overlay = Join-Path $PSScriptRoot 'rebase-6.1.3-overlay.ps1'
    if (-not (Test-Path -LiteralPath $overlay)) { throw "Missing GPT Web 6.1.3 overlay: $overlay" }
    & $overlay -WorkDir $resolvedWork
    if (-not $?) { throw "GPT Web 6.1.3 overlay failed" }

    # Keep upstream's global bridge while GPT Web is running so Desktop model switching continues
    # to work. The launcher now restores native Codex routing on clean quit; runtime-start failure
    # already has an upstream fail-safe restore path.
    $lifecycleRoute = Join-Path $PSScriptRoot 'lifecycle-codex-route.ps1'
    if (-not (Test-Path -LiteralPath $lifecycleRoute)) { throw "Missing Codex route lifecycle overlay: $lifecycleRoute" }
    & $lifecycleRoute -WorkDir $resolvedWork
    if (-not $?) { throw "Codex route lifecycle overlay failed" }

    git diff --check
    if ($LASTEXITCODE -ne 0) { throw "git diff --check failed" }

    Write-Host "Applied Nazar hardening on GPT Web 6.1.3 with lifecycle-scoped Codex routing."
    git diff --stat
    Write-Host "Patch working-tree status:"
    git status --short
  }
  finally { Pop-Location }
}
finally {
  if ($tempPatch -and (Test-Path -LiteralPath $tempPatch)) { Remove-Item -LiteralPath $tempPatch -Force }
}
