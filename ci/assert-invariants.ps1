param(
  [Parameter(Mandatory=$true)][string]$WorkDir,
  [string]$ExpectedUpstream = "fa2d2c6c24926078b46eedb2186f69f2e8d548d7"
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $WorkDir).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Source([string]$relativePath) {
  $path = (Resolve-Path -LiteralPath (Join-Path $root $relativePath)).Path
  return [System.IO.File]::ReadAllText($path, $utf8)
}

function Assert-Contains([string]$name, [string]$text, [string]$needle) {
  if (-not $text.Contains($needle)) { throw "Invariant missing [$name]: $needle" }
  Write-Host "PASS contains: $name"
}

function Assert-NotContains([string]$name, [string]$text, [string]$needle) {
  if ($text.Contains($needle)) { throw "Forbidden regression [$name]: $needle" }
  Write-Host "PASS absent: $name"
}

function Assert-Regex([string]$name, [string]$text, [string]$pattern) {
  if (-not [regex]::IsMatch($text, $pattern, [System.Text.RegularExpressions.RegexOptions]::Singleline)) {
    throw "Invariant regex missing [$name]: $pattern"
  }
  Write-Host "PASS regex: $name"
}

Push-Location $root
try {
  $head = (git rev-parse HEAD).Trim()
  if ($LASTEXITCODE -ne 0) { throw "git rev-parse failed" }
  if ($head -ne $ExpectedUpstream) { throw "Wrong upstream HEAD: expected $ExpectedUpstream, got $head" }
  Write-Host "PASS pinned upstream: $head"
}
finally { Pop-Location }

$worker = Read-Source "src/adapters/chatgpt-web/browser-worker.ts"
$helper = Read-Source "src/adapters/chatgpt-web/browser-helper-main.ts"
$broker = Read-Source "src/adapters/chatgpt-web/turn-broker.ts"
$session = Read-Source "src/chatgpt-session.ts"
$modelSelection = Read-Source "src/adapters/chatgpt-web/model-selection.ts"
$markdown = Read-Source "src/adapters/chatgpt-web/markdown.ts"
$concurrency = Read-Source "src/adapters/chatgpt-web/concurrency.ts"
$codexIntegrationShared = Read-Source "src/codex-integration-shared.ts"
$codexIntegration = Read-Source "src/codex-integration.ts"
$launcherMain = Read-Source "launcher/electron/main.cjs"
$all = $worker + "`n" + $helper + "`n" + $broker + "`n" + $session + "`n" + $modelSelection + "`n" + $markdown + "`n" + $concurrency

# Verified Nazar runtime requirements.
Assert-Regex "send timeout = 90s" $all 'send\s*:\s*90_000'
Assert-Regex "browser page timeout = 120s" $all 'browserPage\s*:\s*120_000'
Assert-Contains "serial attachment upload" $worker 'await input.setInputFiles([file]);'
Assert-NotContains "bulk attachment upload removed" $worker 'await input.setInputFiles(files);'
Assert-Contains "multi-file readiness reverify" $worker 'files.length > 1 ? files : []'

# Concurrency is a requirement, not an optional optimization. The constant is owned by concurrency.ts.
Assert-Regex "five browser tabs preserved" $concurrency 'MAX_CHATGPT_BROWSER_TABS\s*=\s*5'

# Confirmed account throttling must stop retry storms.
Assert-Regex "429 remains terminal/non-retryable" $worker 'rate_limit_exceeded[\s\S]{0,700}retryable\s*:\s*false|retryable\s*:\s*false[\s\S]{0,700}rate_limit_exceeded'

# Desktop model switching only changes the model slug; it does not switch the thread provider.
# Therefore Web mode keeps the upstream global bridge while the launcher is alive. Native Codex
# independence is achieved by restoring config.toml on clean quit and on runtime-start failure.
Assert-Contains "canonical Codex config path retained" $codexIntegrationShared 'return join(getCodexHome(), "config.toml");'
Assert-NotContains "profile-v2 route isolation removed" $codexIntegrationShared 'CODEX_WEB_PROFILE_NAME'
Assert-Contains "global Codex bridge integration retained" $codexIntegration 'const configPath = getCodexConfigPath();'
Assert-Contains "launcher reconnects bridge after runtime readiness" $launcherMain 'const route = await runtimeHost.connectBridgeRoute();'
Assert-Contains "launcher restores native route on clean quit" $launcherMain 'runtimeHost.restoreBridgeRoute("launcher-quit-native-restore")'
Assert-Contains "runtime-start native-route fail-safe retained" $launcherMain 'runtimeHost.restoreBridgeRoute("runtime-start-fail-safe")'
Assert-Regex "clean quit restores route before runtime shutdown" $launcherMain 'restoreBridgeRoute\("launcher-quit-native-restore"\)[\s\S]{0,1200}runtimeSupervisor\?\.shutdown\(\{ cancelActiveTurns: true, force: true \}\)'

# Preserve upstream 6.1.3 Windows/Bun named-pipe completion contract.
Assert-Contains "bounded-vs-longpoll broker split" $broker 'const settleOnResponseFrame = timeoutMs === null;'
Assert-Contains "server-owned broker closure" $broker 'socket.once("close", finishResponse);'
Assert-Regex "client request uses write, not EOF" $broker 'socket\.once\("connect",\s*\(\)\s*=>\s*socket\.write\('
Assert-Contains "unbounded frame settlement" $broker 'if (settleOnResponseFrame) {'
Assert-NotContains "forbid client half-close regression" $broker 'socket.once("connect", () => socket.end('
Assert-NotContains "forbid experimental allowHalfOpen regression" $broker 'allowHalfOpen: true'

# R2: closed-page teardown races must not crash the shared browser helper.
Assert-Contains "assistant binding reconciliation retained" $all 'reconcileAssistantTurnBinding'
Assert-Regex "known closed-page race handling retained" $all 'Target page, context or browser has been closed|page.*isClosed\(\)'

# R3: effort picker activation must stay bounded and diagnosable.
Assert-Contains "R3 effort activation checkpoint" $all 'effort-menu-activation-started'
Assert-Contains "R3 effort activated checkpoint" $all 'effort-menu-activated'

# R4: renderer-only reorder recovery is allowed only through emitted-prefix proof.
Assert-Contains "R4 markdown prefix recovery checkpoint" $all 'markdown-prefix-recovery'

# Test sentinels: these tests are deliberately patch-owned and must exist.
$requiredTests = @(
  'tests/nazar-r4-turn-broker-windows-race.test.ts',
  'tests/nazar-r4-invariants.test.ts',
  'tests/nazar-r4-diagnostic-signatures.test.ts',
  'tests/nazar-r4-markdown-torture.test.ts',
  'launcher/tests/nazar-route-lifecycle.test.cjs'
)
foreach ($test in $requiredTests) {
  if (-not (Test-Path -LiteralPath (Join-Path $root $test))) { throw "Required regression test missing: $test" }
  Write-Host "PASS test sentinel: $test"
}

Write-Host "=== NAZAR HARDENED INVARIANTS: PASS ==="
