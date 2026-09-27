param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [string[]]$Files,
  [int]$ProcessTimeoutSeconds = 300,
  [int]$DefaultTestTimeoutMs = 90000,
  [int]$SlowTestTimeoutMs = 180000
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $WorkDir).Path
$bun = (Get-Command bun -ErrorAction Stop).Source
$watch = Join-Path $PSScriptRoot "watchdog.ps1"

if (-not $Files -or $Files.Count -eq 0) {
  $Files = Get-ChildItem -LiteralPath (Join-Path $root 'tests') -File -Filter '*.test.ts' |
    Sort-Object Name |
    ForEach-Object { '.\tests\' + $_.Name }
}

Push-Location $root
try {
  $index = 0
  foreach ($file in $Files) {
    $index++
    $leaf = Split-Path -Leaf $file
    $testTimeout = $DefaultTestTimeoutMs
    $processTimeout = $ProcessTimeoutSeconds

    # This planning test is CPU-heavy and exceeded Bun's 60s test timeout on one
    # Windows 2022 runner while passing on Windows 2025. Keep it strict, but give
    # it enough time to distinguish slow hardware from an actual hang.
    if ($leaf -eq 'chatgpt-web-usage.test.ts') {
      $testTimeout = $SlowTestTimeoutMs
      $processTimeout = [Math]::Max($processTimeout, 360)
    }

    Write-Host "=== ISOLATED TEST FILE $index / $($Files.Count): $file ==="
    Write-Host "Per-test timeout: ${testTimeout}ms; process watchdog: ${processTimeout}s"
    & $watch -FilePath $bun -Arguments @('test','--timeout',[string]$testTimeout,$file) -TimeoutSeconds $processTimeout -Label "isolated-$leaf"
    $code = $LASTEXITCODE
    if ($null -eq $code) { $code = 0 }
    if ($code -ne 0) { throw "Isolated test file failed: $file (exit=$code)" }
  }
}
finally { Pop-Location }

Write-Host "=== ISOLATED TEST FILES: PASS ($($Files.Count) files) ==="
