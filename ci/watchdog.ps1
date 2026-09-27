param(
  [Parameter(Mandatory=$true)][string]$FilePath,
  [Parameter(Mandatory=$true)][string[]]$Arguments,
  [Parameter(Mandatory=$true)][int]$TimeoutSeconds,
  [string]$Label = "process"
)
$ErrorActionPreference = "Stop"
$stamp = [DateTime]::UtcNow.ToString("yyyyMMdd-HHmmss-fff")
$out = Join-Path $env:RUNNER_TEMP "$($Label -replace '[^A-Za-z0-9_.-]','_')-$stamp.out.log"
$err = Join-Path $env:RUNNER_TEMP "$($Label -replace '[^A-Za-z0-9_.-]','_')-$stamp.err.log"
Write-Host "=== WATCHDOG START: $Label ==="
Write-Host "Executable: $FilePath"
Write-Host "Arguments: $($Arguments -join ' ')"
Write-Host "TimeoutSeconds: $TimeoutSeconds"
$p = Start-Process -FilePath $FilePath -ArgumentList $Arguments -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
$completed = $p.WaitForExit($TimeoutSeconds * 1000)
if (-not $completed) {
  Write-Host "::error::$Label exceeded ${TimeoutSeconds}s; killing process tree"
  & taskkill.exe /PID $p.Id /T /F 2>$null | Out-Host
}
if (Test-Path $out) { Get-Content -LiteralPath $out | Out-Host }
if (Test-Path $err) { Get-Content -LiteralPath $err | Out-Host }
if (-not $completed) { exit 124 }
if ($p.ExitCode -ne 0) { exit $p.ExitCode }
Write-Host "=== WATCHDOG PASS: $Label ==="
