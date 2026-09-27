param([Parameter(Mandatory=$true)][string]$WorkDir,[Parameter(Mandatory=$true)][string]$PatchPath)
$ErrorActionPreference = "Stop"
$expected = "8B1C9C13A79B26B8C3610400E1FE8FB15F41612DC89E0D37D63585E118C7235F"
$patch = [System.IO.Path]::GetFullPath($PatchPath)
$actual = (Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash
Write-Host "Broker overlay SHA256: $actual"
if ($actual -ne $expected) { throw "Broker overlay hash mismatch" }
Push-Location $WorkDir
try {
  git apply --check --whitespace=error-all $patch
  if ($LASTEXITCODE -ne 0) { throw "broker overlay git apply --check failed" }
  git apply --whitespace=error-all $patch
  if ($LASTEXITCODE -ne 0) { throw "broker overlay git apply failed" }
  git diff --check
  if ($LASTEXITCODE -ne 0) { throw "git diff --check failed after broker overlay" }
  Write-Host "Applied broker EOF overlay cleanly."
  git diff --stat -- src/adapters/chatgpt-web/turn-broker.ts
}
finally { Pop-Location }
