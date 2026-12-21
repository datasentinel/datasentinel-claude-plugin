# Real-time analysis

Snapshot of what's happening on an instance **right now** — *"what's running?"*, *"is the database under load?"*, *"any blocking right now?"*, *"check the database's current health"*.

This file covers the procedure and the output shape. Cross-cutting rules (identifier suppression, charts, next-step menu, profile style) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user asks about the current state, not a past period.
- No time window is given and the phrasing is present-tense ("is", "right now", "currently", "at the moment").
- The user asks whether something is happening *now* — blocking, load, slow queries.

If the user names a past window, use `workload.md` instead.

## Special rule: no time-window question

This is the **documented exception** to the skill-wide rule that every tool call with `from_time`/`to_time` requires an explicit user-confirmed window — the rule's home is here, and `diag.md` (its "now" case) and `maintenance.md` (its live funnel) borrow it, each flagging the borrow in its own file. Real-time analysis uses fixed short windows computed from the current time, in UTC (`utc_time = true`); `SKILL.md` → *Time window check* and `references/tools.md` → *Shared required parameters* name this as the one case where `utc_time = true` is set without the user saying UTC. Do not ask the user for a window, and do not default to local time for these calls.

**One exception inside the exception:** the relation fallback in step 4 uses the previous completed **local** hour with `utc_time = false`, because table/index metrics are stamped at `xx:59:59` on the local hourly grid. It is still computed, never asked.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known.

2. **Fire the historical snapshot in parallel** — four calls, all UTC, all in a single parallel batch (a fifth, `get_blocking_scenarios` over the 2-minute window, joins it when `real_time_access = false` — step 3):

   | Tool | Window | Purpose |
   |---|---|---|
   | `get_workload` | last **2 min** | Average active sessions, dominant wait events |
   | `get_system_metrics` | last **3 min** | CPU, memory, I/O pressure on the host |
   | `get_top_queries` | last **3 min** | Top SQL by total time |
   | `get_postgresql_metrics` | last **3 min** | Instance stats, parameter changes |

3. **Fire the live cluster calls** — only if `real_time_access = true`. Run both in parallel, concurrently with or immediately after step 2.

   | Tool | Purpose |
   |---|---|
   | `get_current_sessions` | All active sessions right now |
   | `get_current_blocking_sessions` | Any blocking chains right now |

   If `real_time_access = false`, don't call these tools and don't mention them as options (`SKILL.md` → *Real-time access control*). The session list has no substitute — omit `### Live sessions`. Blocking does: add **`get_blocking_scenarios` over the same 2-minute window** to the step-2 batch, and keep `### Blocking` with a one-line opener — *"Live blocking data is not available on this account; this is the recorded view."* — before its content. The recorded view holds only blocks that outlasted the lock-monitoring delay and were standing at a once-a-minute scan (`references/tools.md`, the `get_blocking_scenarios` row), so an empty result reads *"no recorded blocking in the last 2 minutes"*, never *"no blocking"*. Don't apologise for the missing tools — state the substitution once and move on.

4. **Inspect relation metrics with a live-first fallback.** Apply this step when the real-time analysis needs table/index evidence.

   - **Known relations + `real_time_access = true`** → call `get_current_table_metrics` once per known relation (parallel cap 5), with `schema` resolved per *Single-table tools* in `references/tools.md`. Relations are usually known from a captured/live execution plan or SQL text. This is the preferred route: it returns current index columns (keys and access method, not the full definition), sizes, cumulative scan/DML counters, maintenance state, and the helper's bloat estimate when the `datasentinel_analytics` helper is available. Counters are cumulative since the last statistics reset; never attribute their full values to the current incident.

   - **`real_time_access = false`** → call `get_top_tables` for the **previous completed local hour**, never the current incomplete hour. Compute `to_time = start of current local hour - 1 second` and `from_time = start of that previous hour`; use `utc_time = false`. Example: at 14:35, query 13:00:00–13:59:59 local. This deterministic fallback needs no user confirmation. Label the result as previous-hour context, not current activity.

   - **Relations unknown / broad hot-table survey** → `get_current_table_metrics` cannot discover relation names because it targets one table. Use `get_top_tables` for the previous completed local hour even when real-time access exists, then optionally inspect the returned relations live.

   - If the previous completed hour is empty, report that no hourly relation snapshot was available and offer an earlier hour; do not retry automatically.

5. **Synthesise.** First, apply the reading gate to every response from steps 2–4, including live relation snapshots: read each one's `context` — `sections` first, then `analysis_guide` — *before* its `metrics`. The gate is per call, including the two `get_current_*` live snapshots, which ship their own `analysis_guide`; its thresholds take precedence over generic heuristics (see *Interpreting analytics responses* in `SKILL.md`). Don't start the summary below until you've read the `analysis_guide` of every response you're about to interpret.

   Each section title is a **Markdown `###` heading on its own line**, prose starts on the next line, and the top-line `##` report header names the instance. Omit any section where nothing meaningful is happening — don't print empty sections.

   ```markdown
   ## Real-time snapshot — <instance>, as of <HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### System pressure
   CPU / memory / I/O — call out only what's abnormal.

   ### Session load
   Average active sessions over the last 2 min and the dominant wait.

   ### Top queries (recent)
   The top offender in the last 3 min (SQL snippet per the Technical identifier suppression rule).

   ### PostgreSQL health
   Buffer hit rate and checkpoints only if off; parameter changes only if any. Always read **connection headroom** — the backend count against `max_connections` (both in the `get_postgresql_metrics` response) — and surface it whenever it's elevated: a near-ceiling ratio is an imminent-outage signal and belongs in Key points, not buried here. Read it as *"N of M, minus the reserved slots"*: the count is `numbackends` summed over databases (no backend-type split), and ordinary clients are refused before `max_connections` is reached — `superuser_reserved_connections` (3 by default) and, on PG 16+, `reserved_connections` are held back, and neither value is collected (`references/tools.md` → *Fields that are not what their name suggests*, the `connections_*` row). Never compute the exact refusal point; *"about 3 slots short of the limit"* is as precise as the data allows.

   ### Live sessions  *(real_time_access only)*
   Active backend count — read against `max_connections`, never alone — idle-in-transaction or long-running outliers. Count only the `client backend` rows toward headroom: autovacuum, parallel and background workers and WAL senders draw on their own slot pools. Age an idle-in-transaction session from `xact_start` or `state_change`, **never** from `seconds`, which is the age of its last statement (`references/tools.md`, the `seconds` row). For a session that is not `active`, the query shown is likewise its last statement, never one *running* now (same row).

   ### Blocking  *(live when real_time_access, recorded otherwise — see step 3)*
   One line if none; if present, name the holder and blocked queries (bullets are fine for holder/waiters detail).
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   Note: the `##` header shows the timestamp in **local time** (for the user's benefit) even though the underlying calls used UTC. The user doesn't need to see the UTC conversion.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: the analytical content of `### System pressure` / `### Session load` / … is what collapses; sections carrying their own data table (the live session list) keep it.

6. **Offer next steps** — the two standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*), alongside 1–3 findings-driven candidates. Candidates:
   - Drill into a specific query (`get_query_details`)
   - Check in-progress maintenance operations — running VACUUM / VACUUM FULL / CLUSTER / REPACK (PostgreSQL 19 or later) / index build / ANALYZE / COPY and how far along they are (`get_current_progress_operations`) — only if `real_time_access = true`, and only on a major version the agent covers: nothing below PostgreSQL 12, VACUUM alone on 12, COPY from 14 (`references/tools.md`, the tool's row; check `version` from `get_instances` before offering it, and never read an empty list on an uncovered version as "nothing running"). Especially worth proposing when the snapshot showed a long-running autovacuum/maintenance backend, heavy I/O with no obvious query cause, or `IO` / `Lock` waits that a background operation could explain.
   - Check table/index hot spots using the live-first relation rule in step 4
   - Generate a PDF report for a recent period (generated by the Datasentinel platform) — always keep this one in the menu
   - Generate the assistant-built report — a standing option (`SKILL.md` → *The closing-block invariant*)
   - Repeat the snapshot in a few minutes to track trends

## Charts

When charts are on, they sit in block 3 of the Response stack (see *Data visualization → Response stack* in `SKILL.md`) — after the Key points metric-card widget, before the textual summary. **Do not emit a chart `show_widget` call without having emitted the Key points widget first.** For a real-time snapshot, convey the following — **pick the most relevant chart type for each** (see *When and how* in `references/visualization.md`; don't default to one type):

- Active sessions by wait event (from `get_workload`)
- CPU over the last 3 min (from `get_system_metrics`) — **TECHNICAL only**
- Optional: top queries in the last 3 min, if the window had enough activity to be meaningful

**PLAIN profile.** The snapshot batch is unchanged — both `get_system_metrics` and `get_postgresql_metrics` still run (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*). What changes is the reporting: **drop the CPU chart** (don't substitute a fallback table of the same values), and collapse the `### PostgreSQL health` section to a ladder-1 verdict per `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement* — no hit rate, no checkpoint counts, no parameter names. **Connection headroom keeps its prominence but loses its numbers**: a near-ceiling ratio is an imminent-outage signal and still belongs in Key points, written as *"the database was close to refusing new connections"* rather than as a backend count against a limit. Suppressing the measurement must never suppress that warning.

Cap at 4 charts per response; offer additional ones as a follow-up option.

## Full response stack — worked example (TECHNICAL, charts on)

Same shape as the workload analysis stack in `analyses/workload.md` — read that one first if you haven't already. The only differences here are the top-line header phrasing (*"as of HH:MM"* rather than a window) and the default chart set. The example is a PostgreSQL 15 instance: `LWLock:BufferContent` is the name PostgreSQL 13 to 18 report for that lock (`buffer_content` on 12 and earlier; on 19 the same contention shows as the `Buffer:BufferShared` / `BufferShareExclusive` / `BufferExclusive` events), and the platform stores whichever the instance reports — `references/tools.md` → *Wait-event names — spelling by version*.

```
1. ## Real-time snapshot — pg-crm-3330@:9342, as of 14:37 local

2. show_widget call — Key points metric cards (single call, 2–6 cards):
     "Active sessions — 14 — 3× baseline"
     "Dominant wait — LWLock:BufferContent — 8 of 14 sessions"
     "Top query right now — UPDATE orders SET status = …"
     "Blocking — 1 chain, 22s — victim count: 4"
   ↑ Block 2. First widget call. MUST come before any chart.

3. show_widget call — Bar chart: active sessions by wait event
4. show_widget call — Line chart: CPU over last 3 min
5. show_widget call — Optional: horizontal bar of top queries in last 3 min
   ↑ Block 3. Up to 4 charts.

6. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

7. ### Active sessions
   1–2 sentences on concurrency and user breakdown.

8. ### Top wait events right now
   Pressure shape line + 1–2 sentences.

9. ### Blocking (if present)
   Holder / waiters, duration, victim count.

10. ### Top queries in the last 3 min (if captured)
    1–2 sentences or a short table.

11. **What would you like to do next?**
    Include "repeat the snapshot in a few minutes" as one option.
```

For PLAIN profile, replace step 6 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. Blocks 1–5 and 11 are unchanged.

## Full response stack — charts off

```
1. ## Real-time snapshot — pg-crm-3330@:9342, as of 14:37 local

2. ### Key points
   | Metric            | Value                                      |
   |-------------------|--------------------------------------------|
   | Active sessions   | 14 — 3× baseline                           |
   | Dominant wait     | LWLock:BufferContent — 8 of 14 sessions    |
   | Top query         | UPDATE orders SET status = …               |
   | Blocking          | 1 chain, 22s — victim count: 4             |
   ↑ Two-column Markdown table. First visible ### block under the ## header.
     2–6 rows (one per headline finding). Distinct from any `### Key
     observations` fallback tables in block 4 — those sit inside scaffold
     sections; this one opens the response.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. Scaffold sections (### Active sessions, ### Top wait events right now,
   ### Blocking, ### Top queries in the last 3 min, …).
   Where a chart would have sat in the charts-on version, embed an inline
   `### Key observations` fallback table INSIDE the relevant scaffold
   section — not between ### Key points (block 2) and ### Key findings (block 3).

5. **What would you like to do next?**
   Include "repeat the snapshot in a few minutes" as one option.
```

**Placement rule.** As everywhere (`SKILL.md` → *Response stack — fixed order*): `### Key points` → `### Key findings` → scaffold sections. Never a scaffold section before `### Key points`; never a `### Key observations` table in place of it. Each scaffold section may contain its own `### Key observations` table.


