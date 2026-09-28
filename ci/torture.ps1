param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [int]$FastIterations = 20,
  [int]$LifecycleIterations = 3,
  [int]$SeedBase = 0
)
$ErrorActionPreference = "Stop"
$isolated = Join-Path $PSScriptRoot "test-files-isolated.ps1"
$resilient = Join-Path $PSScriptRoot "bun-test-resilient.ps1"
$resolvedWork = (Resolve-Path -LiteralPath $WorkDir).Path

if (-not (Test-Path -LiteralPath $isolated)) { throw "Missing isolated runner: $isolated" }
if (-not (Test-Path -LiteralPath $resilient)) { throw "Missing resilient Bun runner: $resilient" }

# High-value lifecycle probes first. Each receives a fresh Bun process so a Bun
# teardown crash cannot poison another Frankenstein regression test.
& $resilient -WorkDir $resolvedWork -TestFile '.\tests\nazar-r4-turn-broker-windows-race.test.ts' -TestTimeoutMs 90000 -ProcessTimeoutSeconds 120 -MaxAttempts 2 -Label 'broker-race'
& $resilient -WorkDir $resolvedWork -TestFile '.\tests\turn-broker-lifecycle.test.ts' -TestTimeoutMs 90000 -ProcessTimeoutSeconds 120 -MaxAttempts 2 -Label 'turn-broker-lifecycle'
& $resilient -WorkDir $resolvedWork -TestFile '.\tests\retained-compaction.test.ts' -TestTimeoutMs 120000 -ProcessTimeoutSeconds 180 -MaxAttempts 2 -AdditionalArguments @('--test-name-pattern','active compaction delivers the current result and converts every later MCP call into the checkpoint request') -Label 'retained-active-compaction'

$fast = @(
  '.\tests\nazar-r4-markdown-torture.test.ts',
  '.\tests\nazar-r4-invariants.test.ts',
  '.\tests\nazar-r4-diagnostic-signatures.test.ts',
  '.\tests\browser-turn-binding.test.ts',
  '.\tests\chatgpt-session.test.ts'
)

$life = @(
  '.\tests\browser-response-dom.test.ts',
  '.\tests\browser-worker-contract.test.ts',
  '.\tests\retained-compaction.test.ts',
  '.\tests\server-compaction.test.ts',
  '.\tests\turn-broker-lifecycle.test.ts',
  '.\tests\composer-insert.test.ts',
  '.\tests\environment.test.ts',
  '.\tests\personalization-connector-preflight.test.ts'
)

try {
  for ($i=1; $i -le $FastIterations; $i++) {
    $seed = $SeedBase + ($i * 1000003)
    $env:NAZAR_R4_FUZZ_SEED = [string]$seed
    Write-Host "=== FAST FUZZ iteration=$i / ${FastIterations} seed=${seed}: isolated processes ==="
    & $isolated -WorkDir $resolvedWork -Files $fast -ProcessTimeoutSeconds 180 -DefaultTestTimeoutMs 120000 -SlowTestTimeoutMs 180000
  }
  Remove-Item Env:NAZAR_R4_FUZZ_SEED -ErrorAction SilentlyContinue

  for ($i=1; $i -le $LifecycleIterations; $i++) {
    Write-Host "=== LIFECYCLE iteration=$i / ${LifecycleIterations}: isolated processes ==="
    & $isolated -WorkDir $resolvedWork -Files $life -ProcessTimeoutSeconds 360 -DefaultTestTimeoutMs 120000 -SlowTestTimeoutMs 180000
  }
}
finally {
  Remove-Item Env:NAZAR_R4_FUZZ_SEED -ErrorAction SilentlyContinue
}

Write-Host "=== NAZAR TORTURE GATE: PASS ==="
