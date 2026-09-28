param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [Parameter(Mandatory=$true)][string]$TestFile,
  [int]$TestTimeoutMs = 120000,
  [int]$ProcessTimeoutSeconds = 420,
  [int]$MaxAttempts = 2,
  [string[]]$AdditionalArguments = @(),
  [string]$Label = ""
)

$ErrorActionPreference = "Stop"
if ($MaxAttempts -lt 1) { throw "MaxAttempts must be at least 1" }
$root = (Resolve-Path -LiteralPath $WorkDir).Path
$bun = (Get-Command bun -ErrorAction Stop).Source
if (-not $Label) { $Label = Split-Path -Leaf $TestFile }

# Do not return the attempt state through PowerShell's success pipeline. Some host/
# stream combinations materialize function output as a List[object], which made a
# clean Bun test look like a wrapper failure. Keep structured state explicit instead.
$script:NazarLastBunAttempt = $null

function Invoke-BunAttempt([int]$Attempt) {
  $script:NazarLastBunAttempt = $null
  Write-Host "=== BUN TEST ATTEMPT $Attempt / ${MaxAttempts}: $Label ==="
  Write-Host "TestFile: $TestFile"
  Write-Host "Per-test timeout: ${TestTimeoutMs}ms; process watchdog: ${ProcessTimeoutSeconds}s"

  $psi = [System.Diagnostics.ProcessStartInfo]::new()
  $psi.FileName = $bun
  $psi.WorkingDirectory = $root
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true

  $args = @('test','--timeout',[string]$TestTimeoutMs,$TestFile) + @($AdditionalArguments)
  foreach ($arg in $args) { [void]$psi.ArgumentList.Add([string]$arg) }

  $p = [System.Diagnostics.Process]::new()
  $p.StartInfo = $psi
  if (-not $p.Start()) { throw "Failed to start Bun for $Label" }
  $outTask = $p.StandardOutput.ReadToEndAsync()
  $errTask = $p.StandardError.ReadToEndAsync()
  $completed = $p.WaitForExit($ProcessTimeoutSeconds * 1000)
  if (-not $completed) {
    Write-Host "::error::$Label exceeded ${ProcessTimeoutSeconds}s; killing process tree"
    & taskkill.exe /PID $p.Id /T /F 2>$null | Out-Host
    try { $p.WaitForExit() } catch {}
  }

  $stdout = $outTask.GetAwaiter().GetResult()
  $stderr = $errTask.GetAwaiter().GetResult()
  if ($stdout) { Write-Host $stdout.TrimEnd() }
  if ($stderr) { Write-Host $stderr.TrimEnd() }
  if (-not $completed) { throw "$Label timed out after ${ProcessTimeoutSeconds}s" }

  $combined = "$stdout`n$stderr"
  $bunCrash = ($combined -match 'oh no: Bun has crashed') -or ($combined -match 'panic\(main thread\): Segmentation fault')
  $cleanSummary = ($combined -match '(?m)^\s*0 fail\s*$') -and ($combined -match '(?m)^Ran \d+ tests? across 1 file\.')

  $script:NazarLastBunAttempt = [pscustomobject]@{
    ExitCode = [int]$p.ExitCode
    BunCrash = [bool]$bunCrash
    CleanSummary = [bool]$cleanSummary
  }
}

$results = @()
for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
  Invoke-BunAttempt -Attempt $attempt
  $result = $script:NazarLastBunAttempt
  if ($null -eq $result) {
    throw "Invoke-BunAttempt completed without publishing structured state"
  }
  $required = @('ExitCode','BunCrash','CleanSummary')
  foreach ($property in $required) {
    if (-not ($result.PSObject.Properties.Name -contains $property)) {
      throw "Invoke-BunAttempt structured state is missing property: $property"
    }
  }

  if ($result.ExitCode -eq 0) {
    Write-Host "=== BUN TEST PASS: $Label ==="
    return
  }

  $results += $result
  if (-not $result.BunCrash) {
    throw "$Label failed with exit=$($result.ExitCode); output does not match the known Bun crash signature"
  }

  if ($attempt -lt $MaxAttempts) {
    Write-Warning "$Label hit a Bun runtime crash (exit=$($result.ExitCode)); retrying once in a fresh Bun process"
  }
}

$unsafeCrash = @($results | Where-Object { -not ($_.BunCrash -and $_.CleanSummary) })
if ($results.Count -eq $MaxAttempts -and $unsafeCrash.Count -eq 0) {
  Write-Warning "$Label hit the known Bun teardown crash on every attempt, but every attempt had an explicit '0 fail' + complete one-file summary. Treating only the runner teardown as tolerated."
  return
}

$last = $results[-1]
throw "$Label exhausted $MaxAttempts attempts (last exit=$($last.ExitCode)); refusing to mask a Bun crash that occurred before a clean test summary"
