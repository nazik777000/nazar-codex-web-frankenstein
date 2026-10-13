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
  $path = Join-Path $root $relative
  $parent = Split-Path -Parent $path
  if ($parent -and -not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
  }
  [System.IO.File]::WriteAllText($path, $text, $utf8)
}

function Replace-Required([string]$text, [string]$old, [string]$new, [string]$name) {
  $old = $old.Replace("`r`n", "`n")
  $new = $new.Replace("`r`n", "`n")
  if (-not $text.Contains($old)) { throw "6.1.8 lifecycle anchor missing: $name" }
  return $text.Replace($old, $new)
}

$main = Read-Lf 'launcher/electron/main.cjs'

# Guard the startup side of the lifecycle contract. Upstream already reconnects the bridge only
# after the local runtime is ready; keep that behavior intact so Web models are available while
# the launcher is alive.
$startupReady = '    const runtime = await runtimeSupervisor.startIfConfigured();' + "`n" +
                '    if (runtime.status !== "ready") return runtime;' + "`n" +
                '    const route = await runtimeHost.connectBridgeRoute({ recoveryOnly: true });'
if (-not $main.Contains($startupReady)) {
  throw '6.1.8 startup bridge lifecycle anchor missing'
}

# On a real launcher quit, restore the native Codex route before stopping localhost. This is the
# key behavior Nazar wants: launcher alive => Web bridge route; launcher gone => native route.
$oldQuit = @'
    const activeOperation = runtimeHost?.currentOperation() || browserHost?.currentOperation();
    if (activeOperation) {
      throw new Error(`Wait for ${activeOperation} to finish before quitting Codex Web GPT`);
    }
    await runtimeSupervisor?.shutdown({ cancelActiveTurns: true, force: true });
'@
$newQuit = @'
    const activeOperation = runtimeHost?.currentOperation() || browserHost?.currentOperation();
    if (activeOperation) {
      throw new Error(`Wait for ${activeOperation} to finish before quitting Codex Web GPT`);
    }
    if (!IS_DEV_PROFILE && runtimeHost) {
      const route = await runtimeHost.restoreBridgeRoute("launcher-quit-native-restore");
      if (route.installed && route.active) {
        throw new Error("Codex bridge route remained active while quitting; refusing to leave native Codex pinned to localhost");
      }
    }
    await runtimeSupervisor?.shutdown({ cancelActiveTurns: true, force: true });
'@
$main = Replace-Required $main $oldQuit $newQuit 'clean quit restores native Codex route before runtime shutdown'
Write-Lf 'launcher/electron/main.cjs' $main

$test = @'
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const assert = require("node:assert/strict");

const mainPath = path.resolve(__dirname, "../electron/main.cjs");
const main = fs.readFileSync(mainPath, "utf8");

test("production startup connects the bridge only after runtime readiness", () => {
  const ready = main.indexOf('if (runtime.status !== "ready") return runtime;');
  const connect = main.indexOf('runtimeHost.connectBridgeRoute({ recoveryOnly: true })', ready);
  assert.ok(ready >= 0, "runtime readiness gate missing");
  assert.ok(connect > ready, "bridge route must connect only after runtime is ready");
});

test("clean launcher quit restores native Codex before stopping localhost", () => {
  const quit = main.indexOf("async function requestQuit()");
  assert.ok(quit >= 0, "requestQuit missing");
  const restore = main.indexOf('runtimeHost.restoreBridgeRoute("launcher-quit-native-restore")', quit);
  const shutdown = main.indexOf('runtimeSupervisor?.shutdown({ cancelActiveTurns: true, force: true })', quit);
  assert.ok(restore > quit, "clean quit must restore the native Codex route");
  assert.ok(shutdown > restore, "native route restore must happen before local runtime shutdown");
});

test("runtime startup failure keeps upstream native-route fail-safe", () => {
  assert.match(main, /restoreBridgeRoute\("runtime-start-fail-safe"\)/);
});
'@
Write-Lf 'launcher/tests/nazar-route-lifecycle.test.cjs' $test

Write-Host 'Applied minimal 6.1.8 lifecycle overlay: Web bridge while launcher runs, native route on clean quit.'
