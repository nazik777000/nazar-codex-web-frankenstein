# Nazar Codex Web Frankenstein

Private hardening/validation harness for Nazar's Windows `codex-chatgpt-web` stack.

## Baseline

The CI **always clones upstream at the exact pinned commit** in `UPSTREAM.lock`, then applies `patches/nazar-runtime.patch.gz.b64` (gzip+base64, decoded in CI). We do not blindly track `main` and we do not carry the experimental FIX2/FIX3/FIX4 TurnBroker transport patches that failed on Nazar's Windows machine.

Pinned upstream: `miuuyy/codex-chatgpt-web@2d73f626290a5062825bb595dabb89aaf88d16c5` (6.1.2).

The local patch preserves the already validated Nazar behavior:

- serial attachment upload and readiness checks;
- `send` stage budget = 90 s;
- browser-page acquisition budget = 120 s;
- R2 late Playwright/closed-page/helper-crash containment;
- R3 bounded effort-picker probes plus trusted Enter fallback;
- R4 exact-prefix structural Markdown recovery with fail-closed semantic rewrites;
- diagnostic failure signatures and fuzz/property tests;
- a Windows TurnBroker/compaction race reproduction test.

## Release rule

No installer is considered releasable unless all required Windows jobs are green and the package job publishes an installer artifact plus SHA-256. A final account/UI canary on Nazar's real ChatGPT session is still required because GitHub runners cannot reproduce account-specific `chatgpt.com` DOM/auth/connector behavior.

## CI layers

1. **Patch integrity** — clone exact upstream and require `git apply --check` + `git diff --check`.
2. **Windows broker torture** — Windows 2022 and 2025; named-pipe lifecycle, retained compaction, active-tool/compaction race, repeated race loop.
3. **Failure-class matrix** — DOM binding/rebind, completed-response detection, compaction, multipart/prompt insertion, rate-limit invariants, Markdown remount/reorder fuzz, effort picker, attachments.
4. **Fast fuzz stress** — 20 seeded rounds.
5. **Lifecycle/compaction stress** — repeated full lifecycle group with external watchdogs so a hang becomes a deterministic CI failure.
6. **Full suites + typecheck** — root + launcher.
7. **Package** — Windows installer, SHA-256 manifest, artifact upload.

See `docs/FAILURE_MATRIX.md` for the mapped upstream/user failure classes.
