# Live acceptance canary

Offline/Windows CI can prove source, Bun, named-pipe, lifecycle and packaging behavior. It cannot fully emulate Nazar's authenticated chatgpt.com UI/account/session. This canary is the final gate after CI is completely green.

## Safety rules

- Use read-only / harmless tasks. Do not use a failed turn's **Retry** button when the Web model may already have started tools.
- Keep `Compatibility V1`; do not enable `multi_agent_v2` as a workaround.
- Do not bypass or hammer account rate limits. Confirmed 429 = stop/queue/cool down.
- Do not reduce Web concurrency to 1 as a permanent workaround. Two concurrent Web High projects are an acceptance requirement.

## Required sequence

1. **Ordinary Web High** — fresh conversation, simple read-only tool request, final answer returned to Codex.
2. **MCP round-trip** — multiple harmless native tool calls, all calls reach `pending=0`, one terminal final response.
3. **Two concurrent Web High projects** — launch both close together; both must independently submit, execute and complete without shared-helper failure.
4. **Automatic compaction** — use a sufficiently large existing safe/read-only task so one project reaches structured handoff; it must compact and continue the same native task.
5. **Concurrency + compaction together** — while project A is compacting/continuing, project B performs an ordinary read-only Web High turn. Neither may kill or steal the other's browser/helper state.
6. **Follow-up tool continuity** — send a second message in the continuing native task that requires a harmless Native2 tool call. Connector/tool access must remain present.
7. **Safe-log scan** — export Activity safe log immediately afterward and scan for known signatures.

## Required pass conditions

- no `browser_stream_inconsistent` on renderer-only remounts;
- no `block_order_changed` rejection when emitted Markdown prefix is semantically unchanged;
- no `Target page, context or browser has been closed` unhandled helper crash;
- no `Launcher browser helper exited with status 1` caused by teardown race;
- no unexplained `effort_selection` 120s timeout;
- no premature 20s send timeout;
- no turn retirement while an active MCP request is legitimately progressing;
- no missing response DOM classification while an assistant response is visibly generating without recovery attempts;
- no detached-response terminal failure after compaction without bounded rebind/recovery;
- no retry storm after a confirmed 429;
- both concurrent Web High projects finish independently;
- compaction returns a structured handoff and the original Codex task continues.

## Evidence to preserve

Record installer SHA256, harness commit, upstream commit, launcher version, Codex version, test start/end times, and the privacy-safe Activity export. If a failure occurs, add its exact signature and lifecycle context to `docs/FAILURE_MATRIX.md` before changing code.
