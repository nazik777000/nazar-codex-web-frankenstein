param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [int]$FastIterations = 20,
  [int]$LifecycleIterations = 3,
  [int]$SeedBase = 0
)
$ErrorActionPreference = "Stop"
$bun = (Get-Command bun -ErrorAction Stop).Source
$watch = Join-Path $PSScriptRoot "watchdog.ps1"
$isolated = Join-Path $PSScriptRoot "test-files-isolated.ps1"
$resolvedWork = (Resolve-Path -LiteralPath $WorkDir).Path

function Run([string]$label,[int]$timeout,[string[]]$bunArgs) {
  if (-not $bunArgs -or $bunArgs.Count -eq 0) { throw "$label received no bun arguments" }
  & $watch -FilePath $bun -Arguments $bunArgs -TimeoutSeconds $timeout -Label $label
  $code = $LASTEXITCODE
  if ($null -eq $code) { $code = 0 }
  if ($code -ne 0) { throw "$label failed with $code" }
}

Push-Location $resolvedWork
try {
  Run "broker-race" 90 @("test", ".\tests\nazar-r4-turn-broker-windows-race.test.ts")
  Run "turn-broker-lifecycle" 90 @("test", ".\tests\turn-broker-lifecycle.test.ts")
  Run "retained-active-compaction" 90 @("test", ".\tests\retained-compaction.test.ts", "--test-name-pattern", "active compaction delivers the current result and converts every later MCP call into the checkpoint request")

  $fast = @(
    ".\tests\nazar-r4-markdown-torture.test.ts",
    ".\tests\nazar-r4-invariants.test.ts",
    ".\tests\nazar-r4-diagnostic-signatures.test.ts",
    ".\tests\browser-turn-binding.test.ts",
    ".\tests\chatgpt-session.test.ts"
  )
  for ($i=1; $i -le $FastIterations; $i++) {
    $seed = $SeedBase + ($i * 1000003)
    $env:NAZAR_R4_FUZZ_SEED = [string]$seed
    Write-Host "FAST FUZZ iteration=$i seed=$seed"
    Run "fast-$i-seed-$seed" 120 (@("test") + $fast)
  }
  Remove-Item Env:NAZAR_R4_FUZZ_SEED -ErrorAction SilentlyContinue

  $life = @(
    ".\tests\browser-response-dom.test.ts",
    ".\tests\browser-worker-contract.test.ts",
    ".\tests\retained-compaction.test.ts",
    ".\tests\server-compaction.test.ts",
    ".\tests\turn-broker-lifecycle.test.ts",
    ".\tests\composer-insert.test.ts",
    ".\tests\environment.test.ts",
    ".\tests\personalization-connector-preflight.test.ts"
  )
  for ($i=1; $i -le $LifecycleIterations; $i++) {
    Write-Host "=== LIFECYCLE iteration=$i / $LifecycleIterations: isolated processes ==="
    & $isolated -WorkDir $resolvedWork -Files $life -ProcessTimeoutSeconds 300 -DefaultTestTimeoutMs 120000 -SlowTestTimeoutMs 180000
    $code = $LASTEXITCODE
    if ($null -eq $code) { $code = 0 }
    if ($code -ne 0) { throw "lifecycle-$i failed with $code" }
  }
}
finally {
  Remove-Item Env:NAZAR_R4_FUZZ_SEED -ErrorAction SilentlyContinue
  Pop-Location
}
