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
  if (-not $text.Contains($old)) { throw "Codex route lifecycle anchor missing: $name" }
  return $text.Replace($old, $new)
}

# Desktop Codex binds one provider/route to a live thread. A separate profile-v2 can isolate
# native Codex, but the Desktop model picker only changes the model slug, not the provider.
# Keep upstream's global bridge while the launcher is alive so native<->Web model switching works,
# then restore the user's native route on a clean launcher quit. Runtime-start failures already
# use the upstream fail-safe restore path.
$main = Read-Lf 'launcher/electron/main.cjs'
$main = Replace-Required $main @'
    const activeOperation = runtimeHost?.currentOperation() || browserHost?.currentOperation();
    if (activeOperation) {
      throw new Error(`Wait for ${activeOperation} to finish before quitting Codex Web GPT`);
    }
    await runtimeSupervisor?.shutdown({ cancelActiveTurns: true, force: true });
'@ @'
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
'@ 'clean quit restores native Codex route before runtime shutdown'
Write-Lf 'launcher/electron/main.cjs' $main

# Add a small source-level lifecycle regression test. RuntimeHost already has behavioral route
# connect/disconnect tests; this verifies the launcher actually wires those primitives into startup
# and clean shutdown in the required order.
$test = @'
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const assert = require("node:assert/strict");

const mainPath = path.resolve(__dirname, "../electron/main.cjs");
const main = fs.readFileSync(mainPath, "utf8");

test("production startup reconnects the Codex bridge only after runtime readiness", () => {
  const ready = main.indexOf('if (runtime.status !== "ready") return runtime;');
  const connect = main.indexOf('const route = await runtimeHost.connectBridgeRoute();', ready);
  assert.ok(ready >= 0, "runtime readiness gate missing");
  assert.ok(connect > ready, "bridge route must connect only after runtime is ready");
});

test("clean launcher quit restores native Codex before stopping the runtime", () => {
  const quit = main.indexOf("async function requestQuit()");
  assert.ok(quit >= 0, "requestQuit missing");
  const restore = main.indexOf('runtimeHost.restoreBridgeRoute("launcher-quit-native-restore")', quit);
  const shutdown = main.indexOf('runtimeSupervisor?.shutdown({ cancelActiveTurns: true, force: true })', quit);
  assert.ok(restore > quit, "clean quit must restore the native Codex route");
  assert.ok(shutdown > restore, "native route restore must happen before local runtime shutdown");
});

test("runtime startup failure retains the native-route fail-safe", () => {
  assert.match(main, /restoreBridgeRoute\("runtime-start-fail-safe"\)/);
});
'@
Write-Lf 'launcher/tests/nazar-route-lifecycle.test.cjs' $test

Write-Host 'Applied lifecycle-scoped Codex routing: bridge while launcher runs, native route on clean quit.'
