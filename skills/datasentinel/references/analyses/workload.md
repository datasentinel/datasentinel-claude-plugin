# Workload analysis

Historical investigation of what was happening on an instance during a specific window — *"what ran at 3am?"*, *"why was the database slow between 14:00 and 14:30?"*, *"analyse last night's spike"*.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user names a past window, a past event, or a past time range.
- The user asks about activity, slowness, waits, or top queries over a period.
- The user asks for a "full analysis" or "complete check" of a past window.

If the user is asking about **right now** (no window, live sessions, current blocking), use `real-time.md` instead.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known.

2. **Clarify the time window.** The standard rule — `SKILL.md` → *Step 3 — Choose an instance*, *Time window check* — applies unchanged. Single points in time and vague phrases go through `references/time-windows.md` (the ±10/±20/±30 rules).

   **No tool call until the window is confirmed** — given now, or inherited from this session's last confirmed window when the request continues that analysis, which counts as confirmed and is not re-asked (`SKILL.md` → *Time window check*).

3. **Fire the mandatory starting batch in parallel** — `get_workload`, `get_top_queries`, `get_blocking_scenarios`, `get_top_tables`. Exactly these four, no more, no less. This holds even when the request says *"do a complete analysis"* or *"check everything"*.

   Why all four: `get_top_queries` gives execution statistics that `get_workload` doesn't capture; `get_blocking_scenarios` catches lock contention neither sees; `get_top_tables` surfaces table/index hot spots (heavy sequential scans, dead-tuple bloat, hot indexes) that none of the other three reveal. Firing fewer than four leaves a real diagnostic gap. Adding `get_system_metrics` or `get_postgresql_metrics` to the *initial* batch is still wrong — those are follow-ups proposed after the summary, not part of the opening batch.

   **`get_top_tables` window adjustment.** Its table/index metrics are collected once per hour and stamped at `xx:59:59` (see *Time-window rule for `get_top_tables`* in `references/tools.md`). Widen **only** the window passed to `get_top_tables` so it spans the `xx:59:59` mark(s) of the hour(s) the confirmed window covers — keep the other three tools on the confirmed window unchanged. If the confirmed window is too narrow to contain any `xx:59:59` mark, extend `get_top_tables` to the surrounding hour boundary and note this when presenting the table section.

   **Apply the reading gate to every response before interpreting it.** As each of the four calls returns, read its `context` — `sections` first, then `analysis_guide` — *before* its `metrics`. The gate is per call: each tool ships its own `analysis_guide`, and its thresholds take precedence over generic heuristics (see *Interpreting analytics responses* in `SKILL.md`). Don't begin the synthesis in step 5 until you've read the `analysis_guide` of every response you're about to interpret.

4. **If all four return empty**, the database was idle during the window — *or* monitoring was interrupted. Don't write an empty report — say so in one line and suggest widening the range (±1 hour is a reasonable default) to find nearby activity. When a gap looks suspicious (a window that should have been active comes back empty, or metrics drop to zero mid-window), call `get_annotations` for the same window: a collection failure, agent timeout, or connection-refused annotation explains the gap as a monitoring incident rather than a genuinely idle database. Note that `get_top_tables` can be empty on its own even when the other three have data if the window missed an `xx:59:59` sample — confirm it was widened per the adjustment rule above before concluding there's no table activity.

5. **Synthesise into a single unified summary** using the template below. Each section title is a **Markdown `###` heading on its own line**, with the 1–2 prose sentences starting on the next line. Do not inline titles with prose (`**Title.** prose…` is the anti-pattern — it produces a wall of paragraphs that's hard to scan). Omit any section that has nothing meaningful to report.

   ```markdown
   ## Workload analysis — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Overall session load
   The window's average active sessions — computed as the sum of every wait-event row's `samples` ÷ the number of 10 s buckets, the computation never written — and the dominant event's peak — its `max` in concurrent sessions, or as a ratio to its usual level (`max` ÷ `p75`) — with one clause on whether it's elevated; never a raw sample count, and never a per-event peak presented as the instance's (`references/communication-style-core.md` → *Raw sample-count suppression*).

   ### Top wait events
   The dominant wait type and what it points at.

   ### Top queries by session load
   The top offender(s), SQL snippet (per the Technical identifier suppression rule) and dominant wait.

   ### Top queries by execution stats
   Mention only the cross-reference insight that matters (query in both views, notable discrepancy). Skip this section entirely if nothing interesting.

   ### Top users/processes
   Only include if one user/backend is disproportionately heavy.

   ### Top tables/indexes
   The hottest table(s) by the chosen metric and any notable index hot spot (heavy sequential scans, high dead-tuple counts, a hot index). Cross-reference against the top queries: when a table a top query visibly targets (from its SQL text) also ranks high here — especially on dead tuples — say so explicitly (*"the table the top query hammers is also the one accumulating dead rows"*); that correlation is often the finding. Phrase dead-tuple findings as a bloat *proxy*, never a bloat percentage; the helper's `bloat_size` beside it is an estimate at the last hourly sample (see the *Scope note* in `references/analyses/tables.md`). Skip if nothing stands out.

   ### Blocking scenarios
   One line if none; if present, highlight prominently regardless of length budget (blocking always matters — bullets under the heading are fine for holder/waiters detail).
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: the analytical content of *Top wait events*, *Top queries by session load* and *Blocking scenarios* is what collapses; the per-query list keeps its own data table.

6. **Classify the pressure shape.** Before drafting the next-step menu, identify the dominant pressure shape from `get_workload` and `get_top_queries`. This determines which follow-up tools are worth *proposing* in step 7 — it does **not** authorise running them. The user still picks from the menu; this step just makes sure the menu matches what the data actually showed, instead of offering a generic list every time.

   | Dominant signal | Shape | Follow-up tools to surface |
   |---|---|---|
   | The `CPU` pseudo-event dominates — the sessions were running on CPU — and the waits are minimal | **CPU-bound (provisional)** | `get_query_details` on the top offender for its captured plan (`references/analyses/query.md`), `get_system_metrics` to confirm host CPU pressure — the shape is only *confirmed* by that call, see the note below |
   | `IO:DataFileRead`, `IO:DataFileWrite`, `IO:BufFileRead` / `IO:BuffileRead`, `IO:BufFileWrite` / `IO:BuffileWrite` dominate — or the buffer-pool LWLocks `LWLock:BufferMapping`, `BufferIO` (`IPC` from PG 14, `LWLock` on 13, `buffer_io` before) | **I/O-bound** | the full I/O funnel in `references/analyses/io.md` (`get_top_queries`/`get_top_tables` by I/O, `get_postgresql_metrics`, `get_postgresql_stat_io`, `get_system_metrics`) — reuse this `get_workload` result as its gate |
   | `Lock:*` events dominate (`relation`, `transactionid`, `tuple`, `extend`, …), or `LWLock:LockManager` — the one LWLock that belongs here | **Lock contention** | the lock funnel in `references/analyses/locks.md` (chain reconstruction, root blockers, hot objects) — reuse this `get_workload` result and the `get_blocking_scenarios` result already in hand as its gate; if real-time access is available, `get_current_blocking_sessions` |
   | `IO:WalWrite` / `IO:WALWrite`, `IO:WalSync` / `IO:WALSync`, `IO:WalInitSync` / `IO:WALInitSync`, or the WAL-path LWLocks `LWLock:WALWrite`, `LWLock:WALInsert`, `LWLock:WALBufMapping` dominate | **WAL/commit pressure** | the full WAL funnel in `references/analyses/wal.md` (`get_top_queries` by `wal_bytes`, `get_postgresql_metrics`, `get_top_tables` by `n_tup_upd`, then conditional corroboration) — reuse this `get_workload` result as its gate |
   | `LWLock:BufferContent` dominates (on PostgreSQL 19, the sum of `Buffer:BufferShared`, `Buffer:BufferShareExclusive` and `Buffer:BufferExclusive`) — contention on one hot page already in memory (a right-most index leaf, a small heavily updated table) | **Hot-page contention** | the top statements on the hot table: `references/analyses/query.md` for the statement, `references/analyses/tables.md` for the table — not the I/O funnel, whose buffer-miss rankings will not find a page that is always in memory |
   | `BufferPin:BufferPin` (`Buffer:BufferCleanup` on PostgreSQL 19) dominates — a VACUUM waiting for a cleanup lock on a page another session keeps pinned; in sampled data this is a **manual** VACUUM from a client backend (autovacuum workers and the startup process are excluded at collection), usually a `FREEZE` / aggressive run or an index pass, since an ordinary heap pass skips a pinned page | **Cleanup-lock wait** | `references/analyses/maintenance.md` (not the real-time snapshot): the live progress row of the VACUUM that shows the wait, and the holder *inferred* — no tool names a pin holder, pins are not in `pg_locks` — from its step 2 (`get_current_sessions`): the oldest transaction open before the wait began, typically an open cursor, often idle in transaction (*Long-running ≠ stuck*). The test is whether the wait is still running, not which window was analysed: a "last hour" window can hold a wait that is still there. When `get_current_progress_operations` lists no VACUUM showing it any more, or without `real_time_access`, the holder cannot be inferred: say that a session kept a page pinned, typically through an open cursor, name no session, and never read today's sessions as the holder of a past wait. Not `locks.md`: `get_blocking_scenarios` records no pin |
   | `Client:ClientRead` (or `ClientWrite`) dominates — **active** backends waiting on the application or the network mid-request (the client's next protocol message, the next `COPY FROM` chunk, a slow reader of results); idle and idle-in-transaction backends are **not** in the sampled data (`references/tools.md` → *Fields that are not what their name suggests*, the wait-events row), so this is never an idle-in-transaction pileup | **Application-bound** — not a database problem | no database lever: say plainly that the database side is waiting on its client and point to the application or network side (client think-time, request latency, a saturated link); `references/analyses/diag.md`'s application/network-stall row carries the reading |
   | `IPC:SyncRep` dominates — commits waiting for a synchronous standby to confirm | **Replication-bound commit** | `references/analyses/replication.md` on this instance (the primary) over the same window — the standby's write/flush lag is the cause, not the WAL path; `wal.md` would only confirm the primary itself is fine |
   | Mixed or no clear dominant signal | **Unclear** | Offer the user a choice — don't assume a shape |

   **Route by event, never by wait-event *type*.** The `LWLock` type is not one shape: `LWLock:LockManager` is heavyweight-lock contention (the lock funnel), `LWLock:WALWrite` / `WALInsert` / `WALBufMapping` are the WAL path, `LWLock:BufferMapping` / `BufferIO` are the buffer pool (the I/O funnel), and `LWLock:BufferContent` is contention on one hot page already in memory — its drill-down is the top statements on the hot table (`query.md` / `tables.md`), not a buffer-miss ranking. The PostgreSQL 19 `Buffer` type is not one shape either: `Buffer:BufferCleanup` is the cleanup-lock row, the three content-lock events the hot-page row. A window dominated by `LWLock:WALWrite` is a WAL/commit window and must not reach `locks.md`, where `get_blocking_scenarios` will be empty and the lock funnel has nothing to reconstruct. Likewise no `LWLock` is an `IO`-class event, and there is no `WAL` wait-event *type* at all — the WAL row above is a set of events spanning `IO`, `LWLock` and `IPC`. The routing rule, the per-event list and the spelling note live in `references/tools.md` → *Wait-event names — spelling by version, and the two names that are not PostgreSQL's*.

   **Match the signal names case-insensitively.** The IO-class names changed case in PostgreSQL 17 (`WALSync` on ≤ 16, `WalSync` on 17+; `BufFileRead` / `BuffileRead` likewise) and the platform stores whichever spelling the instance's major reports, so the rows above list both; `IO:WALSync` only exists from PG 12. The rule lives in the same `tools.md` section — don't let one spelling of a sum undercount the other.

   **`CPU` is the platform's pseudo-event, not a PostgreSQL wait event.** It is what the collector stores for an active backend whose `wait_event IS NULL` — a session *running on CPU*. There is no `ActivelyRunning` code. It describes the sessions, not the host: a high `CPU` share says *"the sessions were running on CPU"*, and the **CPU-bound** shape (the host out of CPU) is provisional until `get_system_metrics` shows the host actually busy — read the host's CPU busy share and `load_avg_1m` from that call against its `cores` (cores, not threads, per `references/analyses/system.md`'s load-average rule). The `CPU` event's figures are concurrent sessions at the 10 s sampled instants (`references/communication-style-core.md` → *Raw sample-count suppression*), and a session *running on CPU* includes one waiting in the run queue for a core. The core count comes only from `get_system_metrics`, which is a follow-up and not part of the opening batch, so the synthesis compares nothing against cores: a `CPU` share or peak alone says nothing about host capacity. Once that call has returned, a `CPU` peak well above its `cores` (which exclude SMT threads) is a hint that corroborates the host reading, never a verdict on its own. A high `CPU` share on a host sitting idle means the sessions had CPU to run on and the host was not the limit — the synthesis must not call it CPU-bound. The pseudo-event's definition lives in `references/tools.md` → *Fields that are not what their name suggests* (the wait-events row).

   **PLAIN profile — the follow-up tools are unchanged; the reporting isn't.** `get_system_metrics`, `get_postgresql_metrics`, and `get_postgresql_stat_io` appear in three rows above and stay proposable and callable for both profiles (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*). Two adjustments for a PLAIN-profile user: **phrase the menu option by what it answers, not by what it fetches** — *"check whether the server itself was the limit"*, not *"look at host CPU metrics"* — and report the result as a verdict per `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement*. This file is the main redirect target for a PLAIN-profile user's host question, so the host answer has to be reachable from here; it just arrives as a rung rather than a number.

   **The WAL row is the one exception to "the follow-up tools are unchanged".** `references/analyses/wal.md` is TECHNICAL-only (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*, Gate 1), so for a PLAIN-profile user don't offer it, don't name it, and don't offer it under a plainer label either — the whole analysis is the gated thing, not its vocabulary. Note that this row proposes a *file*, not a tool.

   **What a PLAIN-profile user gets instead — a `wal_bytes` re-rank from this file, not the batch result.** The `get_top_queries` call in step 3's batch uses the default `total_time` ranking, and `references/tools.md` → *`by` values for `get_top_queries`* is explicit that *"ranked by `total_time`, a statement generating most of an instance's WAL routinely sits near the bottom of the list"*. So the WAL-generating statement is **not** reliably in the result already in hand, and treating it as though it were costs the developer the one diagnosis they came for. Instead, when this shape is WAL/commit pressure and the profile is PLAIN, **the follow-up this row proposes is `get_top_queries` with `by = "wal_bytes"`** — offered in step 7's menu like every other follow-up, run only once the user picks it, and phrased by what it answers (*"find which statements are driving the write volume"*), never by the metric it ranks on.

   This is not a loophole in Gate 1. `get_top_queries` is not one of the four restricted tools, and **Gate 2 states the tool batches are identical for both profiles** — what the restriction governs is the *output*. So the call runs, and its result is reported as **application impact with no WAL figures**: the statement, its share of the problem, and what to change in it. Never `wal_bytes` values, never the per-row amplification figure, never checkpoint or `max_wal_size` discussion — those belong to `wal.md`, which stays gated. The commit-path story still arrives as a verdict.

   ❌ **Don't drop the call to keep the output clean.** That is the over-blocking failure named in *What stays open*: withholding the rerank doesn't simplify the answer, it deletes the statement-level diagnosis and leaves a verdict about a statement nobody identified.

   **Name the shape in the synthesis prose.** Under *Top wait events* (step 5), state the pressure shape in plain language — *"Most of the window's time the sessions were running on CPU, not waiting; whether the host was the limit needs the server metrics"* (never *"CPU-bound"* on the `CPU` share alone), *"The window was I/O-bound — reads from table data files dominate"*. This gives the user the same vocabulary the next-step menu is using and makes the menu's choices feel like they follow from the analysis instead of appearing arbitrarily.

   **Translate the wait-event labels for the active profile.** The signal names in the left column are the raw codes as the platform stores them (PostgreSQL's wait events, plus the `CPU:CPU` pseudo-event) — they're how you *recognise* the shape internally, not what the user reads. For PLAIN, use plain-language translations from `references/communication-style-plain.md` in both the prose and the next-step menu. TECHNICAL may see the raw codes.

7. **Offer next steps** — 2–4 concrete options tied to what the data showed, **most impactful first**. The ordering rule is in `references/communication-style-core.md` → *Recommendations — rationale, expected gain, impact order*: option 1 addresses the largest share of the window's database time, ranked by impact × confidence — not the quickest check, not the first signal you noticed. The same order applies to the findings and to any recommendations you make, so finding 1, the top recommendation, and option 1 all point at the same thing. Build the menu from two sources, in this order:
   1. The **shape-specific follow-ups** from step 6 (1–2 options) — these are the ones most likely to move the investigation forward given what the data showed. When the shape produced more than one, rank them by the share of session load each would explain.
   2. The **standing options** that work after any result:
      - Drill into a specific query (stats, full SQL, wait events, plan)
      - Check connection headroom over this window (`get_postgresql_metrics` — connection peaks vs `max_connections`) — propose it when the user mentioned connection errors or the load pattern suggests a session pileup; if saturation is confirmed, the differential in `references/analyses/diag.md` owns the drill-down
      - Widen or shift the window
      - **Generate a PDF report for this period (generated by the Datasentinel platform) — always keep this one in the menu**
      - **Generate the assistant-built report — a standing option (`SKILL.md` → *The closing-block invariant*)**
      - Check live sessions / blocking — only if `real_time_access = true`

   The two standing report options — the platform PDF and the assistant-built report — appear in every single-instance menu (`SKILL.md` → *The closing-block invariant*). Alongside them, offer 1–3 findings-driven options — the shape-specific follow-ups from step 6 plus, where useful, a query drill-down or a window change. When the query↔table cross-reference in step 5 flagged heavy dead-tuple accumulation on a table the top queries target, add the matching drill as an option: the object-health survey (`references/analyses/tables.md`) for the object layer, or the single-query drill (`references/analyses/query.md`), whose step 4 checks the plan-touched tables' bloat proxy directly. If the shape is **Unclear**, drop the shape-specific row and offer the standing options only. Don't propose follow-ups the data doesn't justify (e.g. don't suggest `get_system_metrics` for disk when I/O isn't the issue).

## Charts

When charts are on, they sit in block 3 of the Response stack (see *Data visualization → Response stack* in `SKILL.md`) — after the Key points metric-card widget, before the textual summary. **Do not emit a chart `show_widget` call without having emitted the Key points widget first.** For workload analysis, convey the following — **pick the most relevant chart type for each** (see *When and how* in `references/visualization.md`; don't default to one type):

- Top wait events by total session load (from `get_workload`)
- Top N queries by the chosen `by` metric (from `get_top_queries`), using truncated SQL as labels
- Top tables by the chosen metric (from `get_top_tables`)
- If blocking is present: a **dependency diagram** (blocker → victim), or otherwise lock wait times (from `get_blocking_scenarios`)

Cap at 4 charts per response; offer additional ones as a follow-up option.

## Full response stack — worked example (TECHNICAL, charts on)

The scaffold in step 5 only shows the Markdown sections of the textual summary. Below is the **full visible response stack** for a workload analysis in a charts-on environment, showing every `show_widget` call and where each piece of prose sits relative to them. Read this end-to-end once before running a workload analysis for the first time in a session.

```
1. ## Workload analysis — pg-crm-3330@:9342, 14:00–15:00 local
   ↑ Top-line header. First visible block.

2. show_widget call — Key points metric cards (single call, 5 cards):
     "Session load — ~2 active sessions on average — light, with one lock episode"
     "Peak AAS — 10 — table-level lock waits, during the blocking episode"
     "Dominant state — running on CPU — 44% of total activity"
     "Top query — UPDATE pgbench_accounts — 62.96 GB WAL"
     "Blocking — 1 chain, 200s — pg_sleep() holder"
   ↑ Block 2 of the Response stack. MUST come before any chart. Single show_widget call.

3. show_widget call — Bar chart: top wait events by total session load
4. show_widget call — Horizontal bar chart: top queries by share of session load (%)
5. show_widget call — Top tables by writes (from get_top_tables)
6. show_widget call — Blocking dependency diagram (only if blocking present)
   ↑ Block 3. Up to 4 chart show_widget calls. Never before the Key points widget.

7. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Block 4 begins here — the textual summary. One #### sub-block per headline
     finding, most impactful first; the gain closes each sub-block as a
     blockquote, never as a table column. This is the chat opener of the summary,
     NOT the first block of the response (Key points is). The narrative
     ### Headline block is the HTML report's shape — never chat.

8. ### Overall session load
     That section's table: average active sessions and the dominant event's peak, in sessions or as a ratio to its usual level — never a raw sample count.

9. ### Top wait events
     That section's table: event · share · read. The pressure shape is named in
     the table's read column or in one carve-out line, not in a prose paragraph.
     The 44% CPU row reads "running on CPU — host saturation unconfirmed", not
     "CPU-bound", until get_system_metrics has run.

10. ### Top queries by session load
      Markdown table (Query, Load, CPU, Dominant wait, Notes).
    ### Top queries by execution stats
      Only the cross-reference that matters — as a row, not a paragraph.

11. ### Top tables/indexes (only if something stands out)
    That section's table: hottest table(s) by the chosen metric, notable index
    hot spots; one carve-out line if nothing stands out.

12. ### Blocking scenarios (only if present)
    Bulleted timeline for holder / waiters — the sequential-events carve-out —
    with its conclusion as a Key findings sub-block. One line if no blocking.

13. **What would you like to do next?**
    2–4 numbered options.
    ↑ Block 5. Always last.
```

Note the two `##`-level groupings an earlier version of this example used (*Load shape*, *Where the time went*, *Top queries*) are gone: the response has exactly one `##` header, its top line. Everything below it is `###`.

For PLAIN profile, replace step 7 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. Blocks 1–5 of the scaffold above are unchanged.

## Full response stack — charts off

```
1. ## Workload analysis — pg-crm-3330@:9342, 14:00–15:00 local

2. ### Key points
   | Metric                | Value                                              |
   |-----------------------|----------------------------------------------------|
   | Session load          | ~2 active sessions on average — light              |
   | Peak load             | lock waits at 10 sessions — intermittent, one blocking episode |
   | Dominant state        | running on CPU — 44% of total activity             |
   | Top query             | UPDATE pgbench_accounts — 62.96 GB WAL             |
   | Blocking              | 1 chain, 200s — pg_sleep() holder                  |
   ↑ Two-column Markdown table. First visible ### block under the ## header.
     2–6 rows (one per headline finding). This is distinct from the
     `### Key observations` fallback tables in block 4 below — Key points
     opens the response; Key observations tables sit inside scaffold sections.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   One #### sub-block per headline finding, most impactful first. Same shape as
   the charts-on stack — the rung changes the visuals, never the findings layout.

4. Scaffold sections (### Overall session load, ### Top wait events,
   ### Top queries by session load, ### Top tables/indexes, ### Blocking scenarios, …).
   Where a chart would have sat in the charts-on version, embed an inline
   `### Key observations` fallback table INSIDE the relevant scaffold
   section — not between ### Key points (block 2) and ### Key findings (block 3).
   The fallback table is a per-section chart replacement (≤ 10 rows,
   ranked by the chart's main axis); the Key points table at the top is
   the response-opening headline summary (2–6 rows). They coexist, they
   don't substitute for each other.

5. **What would you like to do next?**
```

**Placement rule.** As everywhere (`SKILL.md` → *Response stack — fixed order*): `### Key points` → `### Key findings` → scaffold sections. Never a scaffold section before `### Key points`; never a `### Key observations` table in place of it. Each scaffold section may contain its own `### Key observations` table. Three distinct blocks, easy to conflate: **Key points** opens the response (2–6 headline metrics), **Key findings** opens the summary (one `####` sub-block per finding, with actions and gains), **Key observations** replaces a chart inside a scaffold section.


