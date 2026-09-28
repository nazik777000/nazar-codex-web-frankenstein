param(
  [Parameter(Mandatory=$true)][string]$WorkDir
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $WorkDir).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Lf([string]$relative) {
  $path = Join-Path $root $relative
  return [System.IO.File]::ReadAllText($path).Replace("`r`n", "`n")
}

function Write-Lf([string]$relative, [string]$text) {
  [System.IO.File]::WriteAllText((Join-Path $root $relative), $text, $utf8)
}

function Replace-Required([string]$text, [string]$old, [string]$new, [string]$name) {
  $old = $old.Replace("`r`n", "`n")
  $new = $new.Replace("`r`n", "`n")
  if (-not $text.Contains($old)) { throw "Codex profile isolation anchor missing: $name" }
  return $text.Replace($old, $new)
}

# Keep Codex's normal user config exactly where Codex expects it. Add a separate profile path
# used only by the GPT Web integration. This preserves native Luna/Sol when the daemon is off.
$shared = Read-Lf 'src/codex-integration-shared.ts'
$old = @'
export function getCodexConfigPath(): string {
  return join(getCodexHome(), "config.toml");
}
'@
$new = @'
export const CODEX_WEB_PROFILE_NAME = "chatgpt-web";

export function getCodexConfigPath(): string {
  return join(getCodexHome(), "config.toml");
}

export function getCodexWebProfilePath(): string {
  return join(getCodexHome(), `${CODEX_WEB_PROFILE_NAME}.config.toml`);
}
'@
$shared = Replace-Required $shared $old $new 'shared config/profile path split'
Write-Lf 'src/codex-integration-shared.ts' $shared

# Every route-management mutation belongs to the Web profile. Re-export both paths so callers can
# explicitly distinguish native Codex state from the opt-in GPT Web profile.
$integration = Read-Lf 'src/codex-integration.ts'
$integration = Replace-Required $integration @'
  getCodexConfigPath,
  getCodexJournalPath,
'@ @'
  getCodexConfigPath,
  getCodexWebProfilePath,
  getCodexJournalPath,
'@ 'integration import web profile path'
$integration = $integration.Replace('getCodexConfigPath()', 'getCodexWebProfilePath()')
$integration = Replace-Required $integration @'
  getCodexConfigPath,
  getCodexHome,
'@ @'
  getCodexConfigPath,
  getCodexWebProfilePath,
  getCodexHome,
'@ 'integration export web profile path'
Write-Lf 'src/codex-integration.ts' $integration

# Journal validation must follow the managed Web profile, never the native config.
$journal = Read-Lf 'src/codex-integration-journal.ts'
$journal = Replace-Required $journal @'
  getCodexConfigPath,
  getCodexJournalPath,
'@ @'
  getCodexWebProfilePath,
  getCodexJournalPath,
'@ 'journal import web profile path'
$journal = $journal.Replace('getCodexConfigPath()', 'getCodexWebProfilePath()')
Write-Lf 'src/codex-integration-journal.ts' $journal

Write-Host 'Separated Codex routing: native config.toml stays native; GPT Web owns chatgpt-web.config.toml only.'
