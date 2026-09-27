# Failure matrix

This matrix is intentionally broader than one bug. It records failure *families* that must remain represented in CI.

| Family | Evidence / upstream examples | CI coverage |
|---|---|---|
| Premature browser send timeout after request already accepted | Nazar pre-R2 runtime | `nazar-r4-invariants`, browser worker contract |
| Effort picker stalls / UI hydration / ghost controls | Nazar R2 runtime; historical picker issues | `chatgpt-session`, R3 fallback regressions |
| File upload races | Nazar serial-attachment patch | browser worker contract + invariant |
| Closed page/context after teardown; shared helper crash | Nazar concurrent compaction; upstream #685-like lifecycle | browser worker contract, compaction-browser-recovery, lifecycle stress |
| `block_order_changed` / renderer remount | upstream #690; Nazar R3 live logs | R4 Markdown property/fuzz + exact-prefix recovery |
| Genuine text/link rewrite after streaming | upstream #631 family | R4 negative fuzz remains fail-closed |
| Visible answer but observer reports no response DOM | upstream #713, #545, #308 families | browser-response-dom + browser-turn-binding |
| Detached assistant / another user turn appears | upstream #674, #687, #708 | browser-turn-binding + lifecycle stress |
| Active MCP call retired around lifecycle boundary | upstream #685; Nazar runtime | retained-compaction + TurnBroker race test |
| Windows named-pipe response/close deadlock | Nazar R4 torture reproduction | dedicated `nazar-r4-turn-broker-windows-race` on Windows 2022/2025 |
| 429 / Too many requests retry storm | upstream #547/#556 family | invariant: confirmed 429 terminal/non-retryable; retry-policy tests |
| Long prompt / composer chunk corruption | upstream #105 family | composer-insert + prompt contract |
| Bigger Context stage/preflight boundary | upstream #552 family | browser-worker contract + server compaction |
| Post-compaction continuation / trusted environment | upstream #424/#557/#619 family | environment + retained/server compaction |
| Retained-chat connector/tool continuity | upstream #428 family | personalization/connector + browser worker contract |
| Multi-project concurrency | Nazar hard requirement; upstream tab pool = 5 | browser-worker contract + lifecycle stress; final live canary uses 2 concurrent Web High projects |

CI cannot predict a future ChatGPT DOM shape that does not exist yet. The defense is property/fuzz coverage, strict invariants, seeded repeatability, watchdogs, and adding each new live failure class to this matrix rather than writing a one-off happy-path test only.
