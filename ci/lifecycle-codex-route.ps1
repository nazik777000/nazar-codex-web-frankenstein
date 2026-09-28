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

# Reverse-migrate the short-lived Nazar profile-v2 build. That build wrote the bridge into
# $CODEX_HOME/chatgpt-web.config.toml and left the normal config.toml native. The new lifecycle
# design must consume that journal safely before installing the global bridge, otherwise setup
# would reject the old journal as targeting the wrong file.
$integration = Read-Lf 'src/codex-integration.ts'
$integration = Replace-Required $integration 'import { dirname } from "node:path";' 'import { dirname, join } from "node:path";' 'integration path import'
$integration = Replace-Required $integration @'
  CODEX_REALTIME_WEBRTC_CALL_BASE_URL,
  getCodexConfigPath,
  getCodexJournalPath,
'@ @'
  CODEX_REALTIME_WEBRTC_CALL_BASE_URL,
  getCodexConfigPath,
  getCodexHome,
  getCodexJournalPath,
'@ 'integration imports Codex home'
$integration = Replace-Required $integration @'
function journalProtocol(journal: Exclude<AnyCodexIntegrationJournal, { version: 2 }>): AppConfig["subagentProtocol"] {
  return journal.version === 8 || journal.version === 9 || journal.version === 10
    ? journal.installed.subagent_protocol
    : "native";
}
'@ @'
function journalProtocol(journal: Exclude<AnyCodexIntegrationJournal, { version: 2 }>): AppConfig["subagentProtocol"] {
  return journal.version === 8 || journal.version === 9 || journal.version === 10
    ? journal.installed.subagent_protocol
    : "native";
}

function isolatedNazarWebProfilePath(): string {
  return join(getCodexHome(), "chatgpt-web.config.toml");
}

function journalTargetsPath(journal: AnyCodexIntegrationJournal, path: string): boolean {
  try {
    assertJournalTargetsConfig(journal, path);
    return true;
  } catch {
    return false;
  }
}

function validateIsolatedNazarWebProfile(journal: AnyCodexIntegrationJournal): void {
  const profilePath = isolatedNazarWebProfilePath();
  assertJournalTargetsConfig(journal, profilePath);
  if (journal.version === 2) {
    throw new Error("Unsupported Nazar isolated-profile journal version 2");
  }
  if (!existsSync(journal.configPath)) {
    throw new Error(`Isolated Codex Web profile is missing: ${journal.configPath}`);
  }
  verifyManagedJournalState(readFileSync(journal.configPath, "utf8"), journal);
}
'@ 'isolated profile reverse migration helpers'

$integration = Replace-Required $integration @'
export function preflightCodexIntegration(
  config: AppConfig,
  options: InstallCodexIntegrationOptions = {},
): void {
  const configPath = getCodexConfigPath();
  const configSnapshot = snapshotFile(configPath, { followSymlink: true });
  const configExists = configSnapshot.exists;
  const currentText = configSnapshot.data?.toString("utf8") ?? "";
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing) assertJournalTargetsConfig(existing, configPath);
'@ @'
export function preflightCodexIntegration(
  config: AppConfig,
  options: InstallCodexIntegrationOptions = {},
): void {
  const configPath = getCodexConfigPath();
  const configSnapshot = snapshotFile(configPath, { followSymlink: true });
  const configExists = configSnapshot.exists;
  const currentText = configSnapshot.data?.toString("utf8") ?? "";
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing && journalTargetsPath(existing, isolatedNazarWebProfilePath())) {
    validateIsolatedNazarWebProfile(existing);
    installConfiguredRoute(
      currentText,
      installedUrl,
      config,
      options.replaceExistingRoute === true,
      options.replaceExistingRoute === true,
    );
    return;
  }
  if (existing) assertJournalTargetsConfig(existing, configPath);
'@ 'preflight accepts previous Nazar isolated profile'

$integration = Replace-Required $integration @'
export function installCodexIntegration(
  config: AppConfig,
  options: InstallCodexIntegrationOptions = {},
): CodexIntegrationJournal {
  const configPath = getCodexConfigPath();
  mkdirSync(dirname(configPath), { recursive: true, mode: 0o700 });
  const configExists = existsSync(configPath);
  const currentText = configExists ? readFileSync(configPath, "utf8") : "";
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing) assertJournalTargetsConfig(existing, configPath);
'@ @'
export function installCodexIntegration(
  config: AppConfig,
  options: InstallCodexIntegrationOptions = {},
): CodexIntegrationJournal {
  const configPath = getCodexConfigPath();
  mkdirSync(dirname(configPath), { recursive: true, mode: 0o700 });
  const configExists = existsSync(configPath);
  const currentText = configExists ? readFileSync(configPath, "utf8") : "";
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing && journalTargetsPath(existing, isolatedNazarWebProfilePath())) {
    validateIsolatedNazarWebProfile(existing);
    const isolatedPath = isolatedNazarWebProfilePath();
    uninstallCodexIntegration();
    if (existsSync(isolatedPath) && readFileSync(isolatedPath, "utf8").trim().length === 0) {
      rmSync(isolatedPath, { force: true });
    }
    return installCodexIntegration(config, options);
  }
  if (existing) assertJournalTargetsConfig(existing, configPath);
'@ 'install reverse-migrates previous Nazar isolated profile'
Write-Lf 'src/codex-integration.ts' $integration

$tests = Read-Lf 'tests/codex-integration.test.ts'
$tests = Replace-Required $tests @'
describe("reversible native Codex route integration", () => {
  test("route install, update, switching and removal preserve a symlinked shared Codex config", () => {
'@ @'
describe("reversible native Codex route integration", () => {
  test("migrates the prior Nazar isolated Web profile back to lifecycle global routing", () => {
    const { codexHome } = fixture();
    const nativePath = join(codexHome, "config.toml");
    const isolatedPath = join(codexHome, "chatgpt-web.config.toml");
    const config = nativeConfig("browser-only");

    // Build a valid managed route/journal with an empty baseline, then relocate the owned state
    // to the profile path to reproduce the short-lived profile-v2 Nazar build.
    const isolated = installCodexIntegration(config);
    const routed = readFileSync(nativePath, "utf8");
    const isolatedJournal = { ...isolated, configPath: isolatedPath };
    expect(uninstallCodexIntegration()).toEqual({ changed: true });

    const original = 'model = "gpt-6-luna"\nmodel_reasoning_effort = "max"\n';
    writeFileSync(nativePath, original);
    writeFileSync(isolatedPath, routed);
    const journalText = `${JSON.stringify(isolatedJournal, null, 2)}\n`;
    writeFileSync(getCodexJournalPath(), journalText);
    writeFileSync(getCodexJournalRecoveryPath(), journalText);

    preflightCodexIntegration(config);
    expect(readFileSync(nativePath, "utf8")).toBe(original);
    expect(readFileSync(isolatedPath, "utf8")).toBe(routed);

    const migrated = installCodexIntegration(config);
    expect(migrated.configPath).toBe(nativePath);
    expect(readFileSync(nativePath, "utf8")).toContain('openai_base_url = "http://127.0.0.1:17841/v1"');
    expect(existsSync(isolatedPath)).toBe(false);

    expect(deactivateCodexIntegration()).toEqual({ changed: true, active: false });
    expect(readFileSync(nativePath, "utf8")).toBe(original);
  });

  test("route install, update, switching and removal preserve a symlinked shared Codex config", () => {
'@ 'isolated profile reverse migration regression test'
Write-Lf 'tests/codex-integration.test.ts' $tests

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

Write-Host 'Applied lifecycle-scoped Codex routing with reverse migration from the prior Nazar profile-v2 build.'
