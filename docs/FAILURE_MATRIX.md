# Failure matrix

This matrix is intentionally broader than one bug. It records failure *families* that must remain represented in CI. A new live failure should become a reproducible class here instead of a one-off patch.

Legend:
- **STATIC/OFFLINE** — deterministic source/unit/property coverage is expected.
- **WINDOWS** — must execute on a real GitHub Windows runner because Bun/named-pipe/process semantics matter.
- **LIVE** — depends on current chatgpt.com DOM/account/session and cannot be proven by CI alone; CI must still test the recovery policy.

| Family | Evidence / examples | Class | Automated gate | Final live canary |
|---|---|---:|---|---|
| Premature browser send timeout after request already accepted | Nazar pre-R2 runtime | STATIC | `send=90s` invariant + browser worker contract | ordinary High turn with tools |
| Effort picker stalls / hydration / ghost controls | Nazar R2 runtime | STATIC + LIVE | R3 activation invariants + `chatgpt-session` | High selector must activate promptly |
| File upload races | Nazar serial-attachment patch | STATIC + LIVE | serial-upload invariant + browser worker contract | multi-file turn |
| Closed page/context after teardown; shared helper crash | Nazar concurrent compaction; upstream #685 family | WINDOWS + LIVE | recovery suites + lifecycle stress | two simultaneous projects, one tears down/compacts |
| `block_order_changed` / renderer remount | upstream #690; Nazar R3 | STATIC + LIVE | R4 Markdown property/fuzz + exact emitted-prefix proof | long rendering/compaction turn |
| Genuine text/link rewrite after streaming | upstream #631 family | STATIC | negative property tests remain fail-closed | no silent acceptance if observed live |
| Visible answer but observer reports no response DOM | upstream #713, #545, #308 | STATIC + LIVE | `browser-response-dom`, `browser-turn-binding`, recovery tests | visible-response compaction |
| Detached assistant / another user turn appears | upstream #674, #687, #708 | STATIC + LIVE | binding + lifecycle suites | long tool turn after compaction |
| Active MCP call retired around lifecycle boundary | upstream #685; Nazar runtime | WINDOWS + LIVE | retained compaction + broker torture | long MCP call spanning lifecycle boundary |
| Windows named-pipe response/close deadlock | Nazar R4 manual reproduction | WINDOWS | 30x `nazar-r4-turn-broker-windows-race`, broker lifecycle and retained-compaction on Windows 2022/2025 | no separate live proof required beyond MCP canary |
| 429 / Too many requests retry storm | upstream #547/#556 | STATIC + LIVE | invariant requires `rate_limit_exceeded` + `retryable:false`; retry-policy suites | if a real 429 occurs, stop/queue; never blind-retry |
| Long prompt / composer chunk corruption | upstream #105 | STATIC + LIVE | `composer-insert` + browser-worker contract | Bigger Context only if needed |
| Bigger Context stage/preflight boundary | upstream #552 | STATIC | server-compaction + browser-worker contract | optional long-context canary |
| Post-compaction continuation / trusted environment | upstream #424/#557/#619 | STATIC + LIVE | environment + retained/server compaction | continue same native task after handoff |
| Retained-chat connector/tool continuity | upstream #428 | STATIC + LIVE | connector preflight + browser worker contract | follow-up requiring Native2 tool |
| Legacy compact passthrough / misleading 404 | upstream #353 | STATIC | compaction routing tests | not required if route unused |
| Compatibility V1 accidentally regresses into V2 encrypted delegation | upstream #297 family | STATIC | configuration/invariant gate; never use V2 as a workaround | verify intended Compatibility V1 setup |
| OpenAI safety refusal on a tool call | upstream #449 family | LIVE | diagnostic/fail-closed handling only; **do not bypass safety** | surface refusal cleanly if encountered |
| Multi-project concurrency | Nazar hard requirement; upstream tab pool = 5 | WINDOWS + LIVE | `MAX_CHATGPT_BROWSER_TABS=5` invariant + concurrent lifecycle coverage | **2 simultaneous Web High projects required** |
| Automatic compaction → new Temporary Chat continuation stall | upstream #561 | STATIC + LIVE | compaction + binding + environment suites | one project must auto-compact and continue |
| Account/browser UI changes not yet seen by this fork | future unknown | LIVE | property tests, strict invariants, bounded watchdogs, fail-closed classifications | safe-log signature scan after canary |

## Release rule

An installer is eligible for live testing only when:

1. the pinned upstream commit and patch SHA match;
2. hardened source invariants pass;
3. Windows 2022 and Windows 2025 broker torture pass;
4. all seeded fuzz/lifecycle matrix jobs pass;
5. known-failure matrix passes on both Windows runners;
6. full root + launcher suites and both typechecks pass on both Windows runners;
7. packaging succeeds and emits an installer SHA256 manifest.

CI cannot predict a future ChatGPT DOM shape that does not exist yet. The defense is to test *properties and lifecycle invariants*, then add every new live failure signature to this matrix and regression corpus before the next release.
