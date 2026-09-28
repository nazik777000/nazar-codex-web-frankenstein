param(
  [string]$Directory = $PSScriptRoot
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $Directory).Path
$files = Get-ChildItem -LiteralPath $root -File -Filter '*.ps1' | Sort-Object Name
if (-not $files) { throw "No PowerShell CI scripts found under $root" }

$failures = New-Object System.Collections.Generic.List[string]
foreach ($file in $files) {
  $tokens = $null
  $errors = $null
  [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
  if ($errors.Count -eq 0) {
    Write-Host "PASS PowerShell syntax: $($file.Name)"
    continue
  }
  foreach ($error in $errors) {
    $line = $error.Extent.StartLineNumber
    $column = $error.Extent.StartColumnNumber
    $message = "$($file.Name):${line}:${column}: $($error.Message)"
    [void]$failures.Add($message)
    Write-Host "::error::$message"
  }
}

if ($failures.Count -gt 0) {
  throw "PowerShell syntax gate failed with $($failures.Count) parser error(s)"
}
Write-Host "=== POWERSHELL CI SYNTAX: PASS ($($files.Count) scripts) ==="
