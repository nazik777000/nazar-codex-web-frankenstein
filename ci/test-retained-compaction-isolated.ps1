param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [int]$ProcessTimeoutSeconds = 180,
  [int]$TestTimeoutMs = 120000
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $WorkDir).Path
$bun = (Get-Command bun -ErrorAction Stop).Source
$watch = Join-Path $PSScriptRoot "watchdog.ps1"
$testFile = Join-Path $root "tests\retained-compaction.test.ts"
if (-not (Test-Path -LiteralPath $testFile)) { throw "retained-compaction test file not found: $testFile" }

# Bun 1.4.0 on GitHub-hosted Windows runners intermittently segfaults after this
# file's assertions have passed when many named-pipe/compaction lifecycle cases share
# one process. Run every plain test() case in a fresh Bun process so a runtime teardown
# defect cannot contaminate the next case or masquerade as a Frankenstein regression.
$source = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $testFile).Path)
if ($source -match '\b(?:test|describe)\.each\s*\(') {
  throw "retained-compaction isolation parser does not support test.each/describe.each; update the CI sharder before continuing"
}

$matches = [regex]::Matches($source, '\btest\(\s*("(?:[^"\\]|\\.)*")\s*,')
$names = New-Object System.Collections.Generic.List[string]
foreach ($m in $matches) {
  $jsonLiteral = $m.Groups[1].Value
  $name = $jsonLiteral | ConvertFrom-Json
  if (-not $names.Contains($name)) { [void]$names.Add($name) }
}
if ($names.Count -lt 20) {
  throw "Expected at least 20 retained-compaction test cases, parsed only $($names.Count); refusing partial coverage"
}

Push-Location $root
try {
  $index = 0
  foreach ($name in $names) {
    $index++
    $pattern = '^' + [regex]::Escape($name) + '$'
    Write-Host "=== RETAINED COMPACTION SHARD $index / $($names.Count): $name ==="
    & $watch -FilePath $bun -Arguments @('test','--timeout',[string]$TestTimeoutMs,'.\tests\retained-compaction.test.ts','--test-name-pattern',$pattern) -TimeoutSeconds $ProcessTimeoutSeconds -Label "retained-$index"
    $code = $LASTEXITCODE
    if ($null -eq $code) { $code = 0 }
    if ($code -ne 0) { throw "Retained compaction shard failed: $name (exit=$code)" }
  }
}
finally { Pop-Location }

Write-Host "=== RETAINED COMPACTION SHARDS: PASS ($($names.Count) tests) ==="
