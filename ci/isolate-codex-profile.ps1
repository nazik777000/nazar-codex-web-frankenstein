param(
  [Parameter(Mandatory=$true)][string]$WorkDir
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $WorkDir).Path
$path = Join-Path $root 'src/codex-integration-shared.ts'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$text = [System.IO.File]::ReadAllText($path).Replace("`r`n", "`n")

$old = @'
export function getCodexConfigPath(): string {
  return join(getCodexHome(), "config.toml");
}
'@
$new = @'
export const CODEX_WEB_PROFILE_NAME = "chatgpt-web";

export function getCodexConfigPath(): string {
  return join(getCodexHome(), `${CODEX_WEB_PROFILE_NAME}.config.toml`);
}
'@
$old = $old.Replace("`r`n", "`n")
$new = $new.Replace("`r`n", "`n")

if (-not $text.Contains($old)) {
  if ($text.Contains('return join(getCodexHome(), `${CODEX_WEB_PROFILE_NAME}.config.toml`);')) {
    Write-Host 'Codex ChatGPT Web profile isolation is already applied.'
    exit 0
  }
  throw 'Could not find Codex config-path anchor for profile isolation.'
}

$text = $text.Replace($old, $new)
[System.IO.File]::WriteAllText($path, $text, $utf8)
Write-Host 'Isolated ChatGPT Web routing in $CODEX_HOME/chatgpt-web.config.toml; default config.toml remains native.'
