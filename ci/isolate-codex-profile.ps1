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
# used only by the GPT Web integration. Native Luna/Sol therefore do not need the Web daemon.
$shared = Read-Lf 'src/codex-integration-shared.ts'
$shared = Replace-Required $shared @'
export function getCodexConfigPath(): string {
  return join(getCodexHome(), "config.toml");
}
'@ @'
export const CODEX_WEB_PROFILE_NAME = "chatgpt-web";

export function getCodexConfigPath(): string {
  return join(getCodexHome(), "config.toml");
}

export function getCodexWebProfilePath(): string {
  return join(getCodexHome(), `${CODEX_WEB_PROFILE_NAME}.config.toml`);
}
'@ 'shared config/profile path split'
Write-Lf 'src/codex-integration-shared.ts' $shared

# Every route-management mutation belongs to the Web profile. The normal base config remains the
# source for native model/context settings. A released global-route installation is treated as a
# migratable legacy state: preflight proves it is reversible, install restores native config first,
# and only then creates the Web profile. If phase two fails, native Codex is already independent.
$integration = Read-Lf 'src/codex-integration.ts'
$integration = Replace-Required $integration @'
  getCodexConfigPath,
  getCodexJournalPath,
'@ @'
  getCodexConfigPath,
  getCodexWebProfilePath,
  getCodexJournalPath,
'@ 'integration import web profile path'

# Route-owned calls become profile-owned. Native config access is injected explicitly below only
# for legacy migration detection, so this bulk replacement cannot accidentally re-hijack Codex.
$integration = $integration.Replace('getCodexConfigPath()', 'getCodexWebProfilePath()')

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

function journalTargetsPath(journal: AnyCodexIntegrationJournal, path: string): boolean {
  try {
    assertJournalTargetsConfig(journal, path);
    return true;
  } catch {
    return false;
  }
}

function validateLegacyGlobalRoute(journal: AnyCodexIntegrationJournal): void {
  const nativeConfigPath = getCodexConfigPath();
  if (!journalTargetsPath(journal, nativeConfigPath)) {
    throw new Error(`Legacy Codex integration journal does not target native config: ${nativeConfigPath}`);
  }
  if (!existsSync(journal.configPath)) {
    throw new Error(`Codex config is missing: ${journal.configPath}`);
  }
  const current = readFileSync(journal.configPath, "utf8");
  if (journal.version === 2) {
    if (existsSync(journal.catalogPath) && sha256(readFileSync(journal.catalogPath)) !== journal.catalogSha256) {
      throw new Error(`Managed legacy catalog changed after setup; refusing profile migration: ${journal.catalogPath}`);
    }
    restoreLegacyV2(current, journal);
    return;
  }
  verifyManagedJournalState(current, journal);
  if (journal.version === 3 || managedJournalIsActive(journal)) restoreManagedRoute(current, journal);
  else verifyRestoredRoute(current, journal);
}
'@ 'legacy global route migration helpers'

$integration = Replace-Required $integration @'
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing) assertJournalTargetsConfig(existing, configPath);
  if (existing && existing.version !== 2) {
'@ @'
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing && journalTargetsPath(existing, getCodexConfigPath())) {
    validateLegacyGlobalRoute(existing);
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
  if (existing && existing.version !== 2) {
'@ 'preflight legacy global route migration'

$integration = Replace-Required $integration @'
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing) assertJournalTargetsConfig(existing, configPath);

  const hasManagedJournal = Boolean(existing && existing.version !== 2);
'@ @'
  const existing = readJournal();
  const installedUrl = routeUrl(config);
  if (existing && journalTargetsPath(existing, getCodexConfigPath())) {
    validateLegacyGlobalRoute(existing);
    uninstallCodexIntegration();
    return installCodexIntegration(config, options);
  }
  if (existing) assertJournalTargetsConfig(existing, configPath);

  const hasManagedJournal = Boolean(existing && existing.version !== 2);
'@ 'install legacy global route migration'

$integration = Replace-Required $integration @'
  getCodexConfigPath,
  getCodexHome,
'@ @'
  getCodexConfigPath,
  getCodexWebProfilePath,
  getCodexHome,
'@ 'integration export web profile path'
Write-Lf 'src/codex-integration.ts' $integration

# Journal recovery must accept both the new Web profile and the released legacy global route while
# migration is pending. New writes still target only the Web profile.
$journal = Read-Lf 'src/codex-integration-journal.ts'
$journal = Replace-Required $journal @'
  getCodexConfigPath,
  getCodexJournalPath,
'@ @'
  getCodexConfigPath,
  getCodexWebProfilePath,
  getCodexJournalPath,
'@ 'journal import both native and web paths'
$journal = Replace-Required $journal @'
  try {
    assertJournalTargetsConfig(journal, getCodexConfigPath());
    if (!existsSync(journal.configPath)) return false;
'@ @'
  try {
    let targetsKnownConfig = false;
    try {
      assertJournalTargetsConfig(journal, getCodexWebProfilePath());
      targetsKnownConfig = true;
    } catch {
      assertJournalTargetsConfig(journal, getCodexConfigPath());
      targetsKnownConfig = true;
    }
    if (!targetsKnownConfig || !existsSync(journal.configPath)) return false;
'@ 'journal recovery accepts web or legacy native config'
Write-Lf 'src/codex-integration-journal.ts' $journal

# Rebase integration tests onto the new ownership boundary instead of skipping them. Existing route
# tests exercise the Web profile; the native context test deliberately continues to read config.toml.
$tests = Read-Lf 'tests/codex-integration.test.ts'
$tests = Replace-Required $tests @'
  getCodexHome,
  getCodexJournalPath,
'@ @'
  getCodexHome,
  getCodexWebProfilePath,
  getCodexJournalPath,
'@ 'integration tests import web profile path'
$tests = $tests.Replace('const configPath = join(codexHome, "config.toml");', 'const configPath = getCodexWebProfilePath();')
$tests = $tests.Replace('const alias = join(codexHome, "config.toml");', 'const alias = getCodexWebProfilePath();')

$nativeContextAnchor = @'
  test("reads an explicit native context override without requiring a selected model", () => {
    const { codexHome } = fixture();
    writeFileSync(
      join(codexHome, "config.toml"),
      [
        "model_context_window = 1_000_000 # explicit override",
        "model_auto_compact_token_limit = 900_000",
        "",
      ].join("\n"),
    );

    expect(readCodexModelContextOverride()).toEqual({
      contextWindow: 1_000_000,
    });
  });
'@
$nativeBoundaryTests = @'
  test("reads an explicit native context override without requiring a selected model", () => {
    const { codexHome } = fixture();
    writeFileSync(
      join(codexHome, "config.toml"),
      [
        "model_context_window = 1_000_000 # explicit override",
        "model_auto_compact_token_limit = 900_000",
        "",
      ].join("\n"),
    );

    expect(readCodexModelContextOverride()).toEqual({
      contextWindow: 1_000_000,
    });
  });

  test("keeps native Codex config byte-for-byte independent from the Web profile lifecycle", () => {
    const { codexHome } = fixture();
    const nativePath = join(codexHome, "config.toml");
    const original = 'model = "gpt-6-luna"\nmodel_reasoning_effort = "max"\n\n[features]\ngoals = true\n';
    writeFileSync(nativePath, original);
    const config = nativeConfig("browser-only");

    installCodexIntegration(config);
    expect(readFileSync(nativePath, "utf8")).toBe(original);
    expect(readFileSync(getCodexWebProfilePath(), "utf8")).toContain(
      'openai_base_url = "http://127.0.0.1:17841/v1"',
    );
    deactivateCodexIntegration();
    expect(readFileSync(nativePath, "utf8")).toBe(original);
    activateCodexIntegration();
    expect(readFileSync(nativePath, "utf8")).toBe(original);
    uninstallCodexIntegration();
    expect(readFileSync(nativePath, "utf8")).toBe(original);
  });

  test("migrates a released global route into the Web profile and restores native Codex", () => {
    const { codexHome } = fixture();
    const nativePath = join(codexHome, "config.toml");
    const webPath = getCodexWebProfilePath();
    const original = 'model = "gpt-6-luna"\nmodel_reasoning_effort = "max"\n';
    writeFileSync(webPath, original);
    const config = nativeConfig("browser-only");

    const current = installCodexIntegration(config);
    const routed = readFileSync(webPath, "utf8");
    const legacy = { ...current, version: 9, configPath: nativePath } as any;
    delete legacy.interruptHook;
    const legacyText = routed.replace(current.interruptHook.fragment, "");
    expect(uninstallCodexIntegration()).toEqual({ changed: true });
    rmSync(webPath, { force: true });

    writeFileSync(nativePath, legacyText);
    const legacyJournal = `${JSON.stringify(legacy, null, 2)}\n`;
    writeFileSync(getCodexJournalPath(), legacyJournal);
    writeFileSync(getCodexJournalRecoveryPath(), legacyJournal);

    const beforePreflight = readFileSync(nativePath, "utf8");
    preflightCodexIntegration(config);
    expect(readFileSync(nativePath, "utf8")).toBe(beforePreflight);

    const migrated = installCodexIntegration(config);
    expect(migrated.configPath).toBe(webPath);
    expect(readFileSync(nativePath, "utf8")).toBe(original);
    expect(readFileSync(webPath, "utf8")).toContain(
      'openai_base_url = "http://127.0.0.1:17841/v1"',
    );
    expect(uninstallCodexIntegration()).toEqual({ changed: true });
    expect(readFileSync(nativePath, "utf8")).toBe(original);
  });
'@
$tests = Replace-Required $tests $nativeContextAnchor $nativeBoundaryTests 'native/profile boundary regression tests'
Write-Lf 'tests/codex-integration.test.ts' $tests

Write-Host 'Separated Codex routing, added legacy global-route migration, and rebased integration tests onto the Web profile.'
