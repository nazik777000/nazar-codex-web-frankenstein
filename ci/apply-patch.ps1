param([Parameter(Mandatory=$true)][string]$WorkDir,[Parameter(Mandatory=$true)][string]$PatchPath)
$ErrorActionPreference = "Stop"
Push-Location $WorkDir
try {
  git rev-parse HEAD
  git apply --check --whitespace=error-all $PatchPath
  if ($LASTEXITCODE -ne 0) { throw "git apply --check failed" }
  git apply --whitespace=error-all $PatchPath
  if ($LASTEXITCODE -ne 0) { throw "git apply failed" }
  git diff --check
  if ($LASTEXITCODE -ne 0) { throw "git diff --check failed" }
  Write-Host "Applied Nazar runtime patch cleanly."
  git diff --stat
}
finally { Pop-Location }
