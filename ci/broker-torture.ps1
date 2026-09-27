param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [int]$Iterations = 30
)

$ErrorActionPreference = "Stop"
$bun = (Get-Command bun -ErrorAction Stop).Source
$watch = Join-Path $PSScriptRoot "watchdog.ps1"
$root = (Resolve-Path -LiteralPath $WorkDir).Path

function Run-Bun([string]$label,[int]$timeout,[string[]]$bunArgs) {
  & $watch -FilePath $bun -Arguments $bunArgs -TimeoutSeconds $timeout -Label $label
  $code = $LASTEXITCODE
  if ($null -eq $code) { $code = 0 }
  if ($code -ne 0) { throw "$label failed with $code" }
}

Push-Location $root
try {
  for ($i=1; $i -le $Iterations; $i++) {
    Write-Host "=== BROKER TORTURE ITERATION $i / $Iterations ==="
    Run-Bun "broker-race-$i" 90 @(
      'test', '.\tests\nazar-r4-turn-broker-windows-race.test.ts'
    )
    Run-Bun "broker-lifecycle-$i" 90 @(
      'test', '.\tests\turn-broker-lifecycle.test.ts'
    )
    Run-Bun "retained-active-compaction-$i" 90 @(
      'test', '.\tests\retained-compaction.test.ts',
      '--test-name-pattern',
      'active compaction delivers the current result and converts every later MCP call into the checkpoint request'
    )
  }
}
finally { Pop-Location }

Write-Host "=== WINDOWS BROKER TORTURE: PASS ($Iterations iterations) ==="
