param(
  [Parameter(Mandatory=$true)][string]$WorkDir
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $WorkDir).Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Read-Lf([string]$path) {
  return [System.IO.File]::ReadAllText($path).Replace("`r`n", "`n")
}

function Write-Lf([string]$path, [string]$text) {
  [System.IO.File]::WriteAllText($path, $text, $utf8)
}

function Replace-Required([string]$text, [string]$old, [string]$new, [string]$name) {
  $old = $old.Replace("`r`n", "`n")
  $new = $new.Replace("`r`n", "`n")
  if (-not $text.Contains($old)) { throw "6.1.3 overlay anchor missing: $name" }
  return $text.Replace($old, $new)
}

$workerPath = Join-Path $root 'src/adapters/chatgpt-web/browser-worker.ts'
$worker = Read-Lf $workerPath

$worker = Replace-Required $worker '  browserPage: 60_000,' '  browserPage: 120_000,' 'browser page timeout'
$worker = Replace-Required $worker '  send: 20_000,' '  send: 90_000,' 'send timeout'

$old = @'
  timeoutMs = CHATGPT_BROWSER_OBSERVATION_PROBE_TIMEOUT_MS,
): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
'@
$new = @'
  timeoutMs = CHATGPT_BROWSER_OBSERVATION_PROBE_TIMEOUT_MS,
): Promise<T> {
  void operation.catch(() => {});
  let timer: ReturnType<typeof setTimeout> | undefined;
'@
$worker = Replace-Required $worker $old $new 'browser observation late rejection guard'

$old = @'
function withBrowserTurnAbort<T>(promise: Promise<T>, signal?: AbortSignal): Promise<T> {
  if (!signal) return promise;
  if (signal.aborted) return Promise.reject(new DOMException("ChatGPT web turn aborted", "AbortError"));
'@
$new = @'
function withBrowserTurnAbort<T>(promise: Promise<T>, signal?: AbortSignal): Promise<T> {
  if (!signal) return promise;
  void promise.catch(() => {});
  if (signal.aborted) return Promise.reject(new DOMException("ChatGPT web turn aborted", "AbortError"));
'@
$worker = Replace-Required $worker $old $new 'turn abort late rejection guard'

$old = @'
    await captureDiagnostic?.("effort-control-ready");
    await throwIfChatGptRateLimitDialog(page);
    let activation = await activateChatGptEffortMenu(page, currentEffort);
    if (modelFamily) activation = await selectChatGptModelFamily(
      activation, modelFamily, () => activateChatGptEffortMenu(page, currentEffort),
    );
    if (activation.method === "pointerdown") {
      await captureDiagnostic?.("effort-menu-pointerdown-fallback");
    }
    await captureDiagnostic?.("effort-menu-open-requested");
'@
$new = @'
    await captureDiagnostic?.("effort-control-ready");
    await throwIfChatGptRateLimitDialog(page);
    await captureDiagnostic?.("effort-menu-activation-started");
    let activation = await activateChatGptEffortMenu(page, currentEffort);
    await captureDiagnostic?.(`effort-menu-activated-${activation.method}`);
    if (modelFamily) {
      await captureDiagnostic?.("model-family-selection-started");
      activation = await selectChatGptModelFamily(
        activation, modelFamily, () => activateChatGptEffortMenu(page, currentEffort),
      );
      await captureDiagnostic?.("model-family-selection-complete");
    }
    if (activation.method === "keyboard") {
      await captureDiagnostic?.("effort-menu-keyboard-fallback");
    } else if (activation.method === "pointerdown") {
      await captureDiagnostic?.("effort-menu-pointerdown-fallback");
    }
    await captureDiagnostic?.("effort-menu-open-requested");
'@
$worker = Replace-Required $worker $old $new 'effort/model-family diagnostics'

$old = @'
    const boundCount = await withChatGptBrowserObservationTimeout(
      withBrowserTurnAbort(binding.locator.count(), signal),
    );
    if (boundCount === 1) return binding;
'@
$new = @'
    if (signal?.aborted) throw new DOMException("ChatGPT web turn aborted", "AbortError");
    if (page.isClosed()) throw chatGptBrowserTabClosedError();
    let boundCount: number;
    try {
      boundCount = await withChatGptBrowserObservationTimeout(
        withBrowserTurnAbort(binding.locator.count(), signal),
      );
    } catch (error) {
      if (signal?.aborted) throw new DOMException("ChatGPT web turn aborted", "AbortError");
      if (page.isClosed()) throw chatGptBrowserTabClosedError();
      throw error;
    }
    if (boundCount === 1) return binding;
'@
$worker = Replace-Required $worker $old $new 'assistant binding closed-page guard'

$old = '    await input.setInputFiles(files);'
$new = @'
    for (const file of files) {
      await input.setInputFiles([file]);
      await composerForm.getByRole("group", { name: file.name, exact: true })
        .or(composerForm.locator(`.composer-attachment-surface:is(button, [role="button"])[aria-label=${JSON.stringify(file.name)}]`))
        .waitFor({ state: "visible", timeout: 60_000 });
      await new Promise(resolve => setTimeout(resolve, 300));
    }
'@
$worker = Replace-Required $worker $old $new 'serial attachment upload'
$worker = Replace-Required $worker '      await Promise.all(files.map(file => (' '      await Promise.all((files.length > 1 ? files : []).map(file => (' 'multi-file attachment reverify'

$old = @'
      const markdownBuffer = new ChatGptMarkdownBuffer();
      const checkpointStream = turn.captureLunaCheckpoint
'@
$new = @'
      const markdownBuffer = new ChatGptMarkdownBuffer();
      let loggedMarkdownSnapshotRecovery = false;
      const checkpointStream = turn.captureLunaCheckpoint
'@
$worker = Replace-Required $worker $old $new 'markdown recovery diagnostic state'

$old = @'
          for (const trace of visibleTrace.observe(snapshot.traceBlocks, snapshot.completionActionVisible)) {
'@
$new = @'
          if (markdownBuffer.usingSnapshotPrefixRecovery() && !loggedMarkdownSnapshotRecovery) {
            loggedMarkdownSnapshotRecovery = true;
            console.warn(
              `[chatgpt-web] browser turn ${turn.traceId} recovered a structural Markdown reorder`
              + " by preserving the exact already-streamed Markdown prefix and deferring the tail",
            );
            await diagnostics.capture(page, "markdown-prefix-recovery");
          }
          for (const trace of visibleTrace.observe(snapshot.traceBlocks, snapshot.completionActionVisible)) {
'@
$worker = Replace-Required $worker $old $new 'markdown recovery diagnostic checkpoint'
Write-Lf $workerPath $worker

$modelPath = Join-Path $root 'src/adapters/chatgpt-web/model-selection.ts'
$model = Read-Lf $modelPath

$old = @'
import { activateChatGptEffortMenu, parseChatGptEffortSliderState } from "../../chatgpt-session";
'@
$new = @'
import type { Locator } from "playwright-core";
import { activateChatGptEffortMenu, parseChatGptEffortSliderState } from "../../chatgpt-session";
'@
$model = Replace-Required $model $old $new 'model-selection Locator import'

$old = @'
type EffortMenu = Awaited<ReturnType<typeof activateChatGptEffortMenu>>;

function familyError
'@
$new = @'
type EffortMenu = Awaited<ReturnType<typeof activateChatGptEffortMenu>>;

const MODEL_PICKER_PROBE_TIMEOUT_MS = 1_500;

async function boundedAttribute(locator: Locator, name: string): Promise<string | null> {
  return locator.getAttribute(name, { timeout: MODEL_PICKER_PROBE_TIMEOUT_MS }).catch(() => null);
}

function familyError
'@
$model = Replace-Required $model $old $new 'bounded model picker attribute helper'
$model = $model.Replace('await option.getAttribute("aria-checked")', 'await boundedAttribute(option, "aria-checked")')
$model = $model.Replace('await powerView.getAttribute("data-model-picker-view")', 'await boundedAttribute(powerView, "data-model-picker-view")')
$model = $model.Replace('await trigger.getAttribute("aria-expanded")', 'await boundedAttribute(trigger, "aria-expanded")')
$model = $model.Replace('await current.getAttribute("aria-checked")', 'await boundedAttribute(current, "aria-checked")')
$model = $model.Replace('await menu.slider.getAttribute("aria-valuemin"), await menu.slider.getAttribute("aria-valuemax"),', 'await boundedAttribute(menu.slider, "aria-valuemin"), await boundedAttribute(menu.slider, "aria-valuemax"),')
$model = $model.Replace('await menu.slider.getAttribute("aria-valuenow"),', 'await boundedAttribute(menu.slider, "aria-valuenow"),')
if ($model.Contains('getAttribute("aria-checked")') -or $model.Contains('getAttribute("aria-valuemin")')) {
  throw '6.1.3 overlay left an unbounded model-picker attribute probe'
}
Write-Lf $modelPath $model

Write-Host 'Applied GPT Web 6.1.3 Nazar overlay: timeouts, teardown guards, serial uploads, diagnostics, bounded model probes.'
