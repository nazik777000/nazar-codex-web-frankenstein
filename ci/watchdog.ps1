param(
  [Parameter(Mandatory=$true)][string]$FilePath,
  [Parameter(Mandatory=$true)][string[]]$Arguments,
  [Parameter(Mandatory=$true)][int]$TimeoutSeconds,
  [string]$Label = "process"
)
$ErrorActionPreference = "Stop"
Write-Host "=== WATCHDOG START: $Label ==="
Write-Host "Executable: $FilePath"
Write-Host "WorkingDirectory: $((Get-Location).Path)"
Write-Host "Arguments: $($Arguments | ForEach-Object { '[' + $_ + ']' } | Join-String -Separator ' ')"
Write-Host "TimeoutSeconds: $TimeoutSeconds"

$psi = [System.Diagnostics.ProcessStartInfo]::new()
$psi.FileName = $FilePath
$psi.WorkingDirectory = (Get-Location).Path
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
foreach ($arg in $Arguments) { [void]$psi.ArgumentList.Add($arg) }

$p = [System.Diagnostics.Process]::new()
$p.StartInfo = $psi
if (-not $p.Start()) { throw "Failed to start $Label" }
$outTask = $p.StandardOutput.ReadToEndAsync()
$errTask = $p.StandardError.ReadToEndAsync()
$completed = $p.WaitForExit($TimeoutSeconds * 1000)
if (-not $completed) {
  Write-Host "::error::$Label exceeded ${TimeoutSeconds}s; killing process tree"
  & taskkill.exe /PID $p.Id /T /F 2>$null | Out-Host
  try { $p.WaitForExit() } catch {}
}
$outText = $outTask.GetAwaiter().GetResult()
$errText = $errTask.GetAwaiter().GetResult()
if ($outText) { Write-Host $outText.TrimEnd() }
if ($errText) { Write-Host $errText.TrimEnd() }
if (-not $completed) { exit 124 }
$code = $p.ExitCode
if ($code -ne 0) { exit $code }
Write-Host "=== WATCHDOG PASS: $Label ==="
exit 0
