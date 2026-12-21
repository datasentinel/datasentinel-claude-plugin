# Fleet / multi-instance analysis

Cross-instance survey of session load across **many** PostgreSQL instances at once — *"which instances are busiest right now?"*, *"how is production overall?"*, *"compare the CRM databases"*, *"where should I look first across the fleet?"*. This is the **breadth-first** analysis: it ranks instances by workload and surfaces each one's dominant wait, so the user knows *which* instance to drill into before spending a single-instance analysis on it.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user asks about **several** instances, a **cohort** (a tag like application / environment / datacenter), or the **whole fleet** — not one named instance.
- The user wants to know *where* to look — *"which database is the busiest?"*, *"anything hot in production?"*, *"rank our instances by load"*.
- A natural opener before a single-instance analysis when the instance hasn't been chosen yet.
- The user asks a fleet-wide question about **one subsystem** (*"which instances do the most I/O?"*, *"any replica lagging?"*) — same breadth-first idea, different ranking metric; see *Subsystem sweep* below.

If the user has already named **one** instance and wants depth (top queries, blocking, tables), use `workload.md` (past window) or `real-time.md` (now) instead — those go deep on a single instance; this one goes wide across many.

## The tool

This analysis is built on **`get_workload_summary`** — a single InfluxDB call that returns active-session load grouped **by instance and wait event**, with instances ranked busiest-first. It is the one analytics tool designed for breadth:

- It accepts an **empty** `filters` list (`[]`) → every instance the caller is allowed to see.
- Or a **cohort tag filter** (not `pg_instance`) → e.g. `[{"tag": "application", "value": "crm"}]`, `[{"tag": "environment", "value": "production"}]`, `[{"tag": "datacenter", "value": "par1"}]`. Any tag exposed by `get_instances` works: `application`, `environment`, `datacenter`, `provider`, `location`.
- It still takes `from_time`, `to_time`, and `utc_time` like the other analytics tools (no token — the connection is authenticated by the host).

See `references/tools.md` → *Cohort filters (`get_workload_summary`)* for the exact argument rules.

**Response shape.** The metrics live under **`metrics.by_instance_and_wait_event`** — an array of instances sorted by `samples_total` descending. Each instance row carries `pg_instance`, `samples_total`, and a `wait_events` array (sorted by `samples` descending, capped at the `top_events` busiest events — default 15). Each wait event carries `wait_event_type`, `wait_event`, `samples`, `instance_impact_percent` (the event's share of *that instance's* total wait), and the per-event distribution `avg / min / max / p75 / p90 / p95 / p99` — **per event, never per instance**: there is no instance-level percentile anywhere in the response, and percentiles of different events do not sum, so an instance's "peak" can only be the `max` of its *dominant* event, labelled as such. `avg` is floored over every 10 s bucket including empty ones (0 for most events) and `min` is 0 as soon as one bucket was empty — never print either as an average session count (an average is `samples` ÷ the number of 10 s buckets), and never call an event bursty by comparing `p95` with `avg` (`references/tools.md` → *Fields that are not what their name suggests*). Event descriptions are deduplicated into **`metrics.wait_event_catalog`** (`wait_event_types` and `wait_events` lookup maps) instead of being repeated per instance. When an instance has more distinct events than `top_events`, the last `wait_events` entry has `wait_event` = `others` with only `events_grouped`, `samples`, and `instance_impact_percent` — residual load, never a specific wait. This tool follows the same reading gate as the other analytics tools: read `context.sections.by_instance_and_wait_event` for the authoritative field reference, **then `context.analysis_guide` for the ranking/threshold rules**, and only then the metrics (see *Interpreting analytics responses* in `SKILL.md`).

**`samples_total` and `samples` are internal ranking inputs only** — they are **counts of sampled active sessions, one per session per 10 s** (the agent samples every 10 s), and their size grows with the window (`references/tools.md` → *Fields that are not what their name suggests*). Rank and sort with them, derive shares and ratios from them, and derive an instance's **average active sessions** as `samples_total` ÷ the number of 10 s buckets in the window, but never print the counts themselves in prose, tables, Key points, or chart values. The per-event `max / p75…p99` percentiles are **concurrent sessions** at the sampled instants: show the dominant event's peak as its `max` in sessions, named for the event (*"WAL writes peaked at 30 sessions"*), or as a **ratio to its own typical level** (`max` ÷ `p75` — the response carries no median; *"about 4× its usual level"* — and *intermittent* when `p75` is 0, an event absent from most buckets), and say there is no instance-level peak: percentiles of different events do not sum. Full rule, with the unit settled: *Raw sample-count suppression* in `references/communication-style-core.md`.

**A ratio to the median needs a non-idle median.** *"3.1× the cohort median"* is undefined when the median instance has negligible load (a fleet where half the instances were idle has a median near zero, and every busy instance becomes "hundreds of times" the median). In that case rank on share of the cohort total instead, and say how many instances carried negligible load.

## Procedure

1. **Resolve the scope.** Decide what set of instances the user means and translate it to a `filters` argument:
   - whole fleet / "everything" / "all instances" → `filters = []`
   - a cohort ("production", "the CRM databases", "everything in par1") → a single non-`pg_instance` tag filter, e.g. `[{"tag": "environment", "value": "production"}]`
   - if the cohort is ambiguous (you don't know which tag value matches their words), call `get_instances` once and read the `tags` field to find the right tag/value, then build the filter. Don't guess a tag value that might not exist.

   Do **not** require a single `pg_instance` here — that's the whole point of this analysis. If the user actually named one instance, redirect to `workload.md` / `real-time.md`.

2. **Confirm the time window.** Same rule as every historical analysis: ask for `from_time` and `to_time` explicitly (window ≤ 24h) — or inherit the window this session last confirmed when the request continues that analysis, a re-scope to another cohort included — but not the *wider window* re-scope, which is a new window and is asked (`SKILL.md` → *Time window check*) — unless the phrasing is present-tense ("right now", "currently") — in which case use a short trailing window computed from now in UTC (`utc_time = true`), the same exception `real-time.md` documents. For vague phrases or single points, load `references/time-windows.md`. **No tool call until the scope and window are settled.**

3. **Call `get_workload_summary` once** with the resolved `filters` and window. One call covers the whole cohort — do **not** fan out one `get_workload` per instance; that's the inefficiency this tool exists to avoid. When it returns, read its `context` — `sections`, then `analysis_guide` — before the metrics, per the reading gate above; don't rank or summarise until you've read the `analysis_guide`.

4. **If it returns empty**, either the cohort was idle over the window or the filter matched no instances. Distinguish the two: if you're unsure the filter matched anything, call `get_instances` to confirm the cohort is non-empty before reporting "no activity". A genuinely empty-but-valid cohort gets one line ("no measurable session load across the N instances in <cohort> during the window") plus a suggestion to widen the window.

5. **Synthesise — a ranked, breadth-first view.** Lead with the ranking; the user's first question is *which instance*, not *what wait event*. Each section title is a **Markdown `###` heading on its own line**, prose on the next line. Omit sections with nothing to report.

   ```markdown
   ## Fleet workload — <cohort label>, <HH:MM>–<HH:MM> local  (<N> instances)

   ### Key points
   2–6 headlines — busiest instance + its load, how concentrated the load is across the fleet,
   the single dominant pressure shape fleet-wide (by event, see *Dominant wait shapes*), any instance that's an outlier. See *Key points* in
   `SKILL.md` for the mandatory rendering (metric cards with charts on; two-column table with charts off).
   Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Busiest instances
   A ranked table of **four columns, never more**: `Instance | Share | Dominant wait | Peak`. The
   wait and its `instance_impact_percent` share one cell (`WAL writes · 63%` — the wait paraphrased
   per the active profile, never the raw code), the peak is one cell and is **the dominant event's
   `max`, in sessions or as a ratio to its `p75` (or *intermittent* when `p75` is 0; say which)** — e.g. `WAL writes peaked at 30 sessions, ~4× usual` — because the response carries no
   instance-level figure (see *Response shape*), and there is no rank column — the rows are already in rank order. Instance
   names are long and unbreakable, so this is the table most likely to scroll sideways; a fifth or
   sixth column (rank, the wait's share on its own) is the overflow observed in the field. See
   *Every table goes through a width pass* in `references/communication-style-core.md`. Top 5–10
   rows; note how many instances had negligible load rather than listing them all.
   Rank on `samples_total` internally, but **never print it** — render the instance's share of the
   cohort total (its `samples_total` ÷ the sum across instances) or, when the median instance is not
   idle, a ratio to the median instead. See *Raw sample-count suppression* in `references/communication-style-core.md`.

   ### Load distribution
   One or two sentences: is the load concentrated on one or two instances, or spread evenly? This
   frames where attention should go.

   ### Dominant wait shapes
   The recurring **pressure shapes** across the cohort and which instances each one points at —
   classified **by event**, into the shapes of `workload.md` step 6: I/O-bound (`IO:DataFileRead`
   and the buffer-pool LWLocks `BufferMapping` / `BufferIO`), lock contention (`Lock:*`, `LWLock:LockManager`), WAL/commit
   pressure (`IO:WalWrite` / `WalSync`, `LWLock:WALWrite` / `WALInsert`), hot-page contention
   (`LWLock:BufferContent`; on PostgreSQL 19 the `Buffer` content-lock events), cleanup-lock wait
   (`BufferPin`; `BufferCleanup` on 19), replication-bound commit
   (`IPC:SyncRep`), application-bound (`Client:ClientRead` / `ClientWrite` — the database waiting on its clients), and running on CPU for the `CPU` pseudo-event. Never by `wait_event_type`:
   there is no `WAL` type and `CPU` is the platform's own bucket (`references/tools.md` →
   *Wait-event names — spelling by version, and the two names that are not PostgreSQL's*). Group
   instances by shape rather than repeating per-instance detail.
   ```

   **A dominant `CPU` share is "elevated, sessions running on CPU", not "CPU-bound".** `CPU:CPU` is what the collector stores for an active backend with `wait_event IS NULL` — a session running on CPU — and the summary carries no core count, so even a high peak is high only relative to an unknown capacity. From this tool alone an instance is **elevated**; it becomes *CPU-bound* only when `get_system_metrics` on that instance shows the host busy, which is the drill-down, not this turn. The same caution runs the other way: replication is not wholly invisible here — `IPC:SyncRep` on a primary is commits waiting for the synchronous standby, a replication signal (`references/analyses/replication.md`), not WAL pressure.

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: **the ranked instance table is data, not findings** — it keeps its own columns and its place in the stack, in both profiles, and it is not the findings' own two-column table. The TECHNICAL rendering of the same content is the paragraph above.

6. **Offer next steps — always a drill-down into one instance.** The fleet view is a triage step; its primary follow-up is going deep on whichever instance it surfaced. Build a 2–4 option menu:
   1. **Drill into the busiest (or a named) instance** — a single-instance workload analysis (`references/analyses/workload.md`) over the same window — inherited, named in the pre-call sentence and not put back as a question (`references/time-windows.md` → *A window confirmed earlier in this session — reuse it, name it, don't re-ask*) — or a real-time snapshot (`references/analyses/real-time.md`) if the user is asking about *now*. This is the standing primary option. **When the user takes it, the target is the top row of the ranking just shown** — its `pg_instance` came from the platform, so it is resolved (`SKILL.md` → *Choose an instance*, step 1): the drill-down turn opens with the pre-call sentence and the workload batch (after the step-10 agent-version sentence, when that instance owes one). No second `get_workload_summary` call to find the busiest instance, no `get_instances` call to re-verify it (the ranking row is the platform's own proof), no instance confirmation, no window question — that round-trip is the failure `SKILL.md` → *Time window check* forbids by name.
   2. Shape-specific: if one wait class dominates the cohort, point at the matching deep analysis (e.g. I/O-bound cohort → `references/analyses/io.md` on the worst instance).
   3. Re-scope: a different cohort, a wider window, or the whole fleet.
   4. Generate the assistant-built report — a standing option (`SKILL.md` → *The closing-block invariant*). It can hold the whole ranking, so it is the report option that fits a fleet result.

   **No PDF option in a fleet menu — this analysis is the one place the standing PDF row is hidden.** A server-side PDF is a report on a single instance, and this turn hasn't chosen one; offering it here produces an option the user can't act on until they answer *"which instance?"*. The rule and its scope table are in `SKILL.md` → *Which report options a menu carries* in `references/response-close.md`, and this applies to **both** modes of this file — the fleet ranking and the *Subsystem sweep* below.

   **The drill-down carries it instead.** Option 1 above leads to a single-instance analysis, and *that* menu offers the PDF — so the option is one step away, not lost. Don't substitute a *"generate a PDF for the busiest instance"* row (the instance still isn't chosen — that's the hidden option relabelled), and don't mention the PDF in the prose instead. If the user asks for one outright, don't refuse: resolve the instance first, then generate it.

   Alongside the HTML option keep the drill-down and any shape-specific or re-scope option tied to what the ranking showed.

## Subsystem sweep (fleet × one subsystem)

Sometimes the fleet question targets a **specific subsystem**, not general load — *"which instances are doing the most disk I/O?"*, *"any replica lagging across production?"*, *"which hosts are CPU-bound?"*, *"where is table bloat worst?"*. `get_workload_summary` alone can't answer these; the subsystem data lives in per-instance tools. The sweep bolts a breadth pass onto them:

1. **Resolve the cohort and window** exactly as in the main procedure (steps 1–2).
2. **Narrow before fanning out.** A sweep costs one call per instance, so cut the candidate set first:
   - Wait-visible subsystems (I/O, locks, sessions running on CPU for a CPU question) → run `get_workload_summary` first and keep only the instances where those *events* are material. Often this triage alone answers the question — except for CPU, where it only shortlists: the host verdict is the gate tool's.
   - Subsystems invisible or nearly invisible to wait sampling (replication, table health, host memory/swap) → derive candidates from `get_instances` instead (e.g. `type` for replication topology, cohort tags), and confirm the fan-out size with the user when it exceeds ~10 instances. Replication has one sampled tell: a primary with a material `IPC:SyncRep` share belongs on the candidate list.
3. **Fan out the subsystem's gate tool** — the *first* tool of the matching single-instance analysis, one call per candidate, same window: I/O → `get_postgresql_stat_io` (PG 16+ only — fall back to `get_postgresql_metrics` below 16), host → `get_system_metrics`, replication → `get_replication_metrics`, tables → `get_top_tables`, locks → `get_blocking_scenarios`. **Batch in groups of ≤ 5 parallel calls** (the cap in `SKILL.md`), waiting for each batch before the next. Read each response's `context` before its `metrics` — the gate applies per call.
4. **Rank and present fleet-style.** Same output shape as the main procedure (Key points → ranked table → distribution → shapes), but ranked by the subsystem's headline metric instead of session load: buffer misses (`pg_stat_io.reads` / `blks_read` count blocks fetched outside PostgreSQL's buffers — shared, or the local buffers of a temporary table — many of which the kernel page cache served; say "buffer misses", not "shared-buffer misses" or "physical reads", until the host confirms storage pressure — `references/analyses/io.md` → *A buffer miss is not a disk read*), lag seconds, iowait, dead tuples, or **derived** blocked time (there is no blocked-time field; it is built from the scenarios' durations the way `locks.md` does). Note instances skipped (version gate, no replication, empty) in one line — no silent truncation.
5. **Hand off deep.** The primary next-step is always the matching single-instance analysis (`io.md`, `system.md`, `replication.md`, `tables.md`, `locks.md`) on the instance the sweep surfaced — reuse the already-fetched gate result there. **For a PLAIN-profile user, never hand off to `system.md` or `replication.md`** — they are TECHNICAL-only (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*); route to `io.md`, `workload.md`, or `diag.md` on that instance instead.

The sweep is a breadth pass, not N full deep-dives — one gate tool per instance, never the full per-instance funnel across the whole cohort.

**Profile gate on the sweep axis.** A sweep's whole output is a table *ranked by the gate tool's numbers*, so when the gate tool is one of the four restricted for PLAIN, there is nothing left to show that profile — a ranking with the numbers stripped is not a ranking. Therefore:

| Sweep axis | Gate tool | PLAIN |
|---|---|---|
| Host / CPU / memory | `get_system_metrics` | 🛑 TECHNICAL only |
| Replication lag | `get_replication_metrics` | 🛑 TECHNICAL only |
| Disk I/O | `get_postgresql_stat_io` (or `get_postgresql_metrics`) | 🛑 TECHNICAL only |
| Table health / bloat | `get_top_tables` | ✅ open |
| Locks | `get_blocking_scenarios` | ✅ open |
| General load (main procedure) | `get_workload_summary` | ✅ open |

For a PLAIN-profile user asking a gated fleet question (*"which hosts are CPU-bound?"*, *"any replica lagging across production?"*, *"which instances do the most disk I/O?"*), redirect to the application-facing equivalent — *"which of your databases are under the most pressure right now?"* — and run the **main fleet procedure** on `get_workload_summary`, which is unrestricted and answers the question they actually have. Ask; don't announce a restriction.

## Charts

When charts are on, they sit in block 3 of the Response stack (after the Key points metric-card widget, before the textual summary). **Do not emit a chart `show_widget` call without having emitted the Key points widget first.** For a fleet analysis, the most useful charts are:

- **Instances ranked by session load** — a horizontal bar per instance, busiest at top. This is the headline chart; it *is* the analysis. Order the bars by `samples_total`, but plot each instance's **share of the cohort's total session load (%)** — a raw sample count must never appear as a bar value or axis title (see *Raw sample-count suppression* in `references/communication-style-core.md`).
- **Stacked wait-event composition per instance** — a stacked bar where each instance's bar is split by pressure shape (segments as percentage shares, not sample counts; shapes by event as in *Dominant wait shapes*, not by `wait_event_type`), so the user sees both *how much* and *what kind* of load at a glance. Colour each shape by its class palette (see *Design rules → 4a* in `references/visualization.md`), so the same class reads the same colour across instances.

Cap at 4 charts per response; offer additional ones as a follow-up.

## Full response stack — worked example (TECHNICAL, charts on)

Same shape as the workload analysis stack in `analyses/workload.md` — read that one first if you haven't. The differences are the cohort-level header and the ranking-first content.

```
1. ## Fleet workload — production (24 instances), 14:00–15:00 local
   ↑ Top-line header. First visible block. Names the cohort and instance count.

2. show_widget call — Key points metric cards (single call, 4 cards):
     "Busiest — pg-crm-3330@:9342 — 38% of all session load"
     "Load concentration — top 3 instances = 71% of all session load"
     "Dominant shape fleet-wide — I/O-bound (data-file reads) — 9 of 24 instances"
     "Outlier — pg-billing-2 — elevated, running on CPU; peaked at ~4× its usual level"
   ↑ Block 2. MUST come before any chart. Single show_widget call. The outlier
     card says "elevated", not "CPU-bound": the summary has no host data and no
     core count; the peak is the dominant event's max, the only peak the response has.

3. show_widget call — Horizontal bar: instances ranked by total session load
4. show_widget call — Stacked bar: wait-event composition per top-N instance
   ↑ Block 3. Up to 4 charts. Never before the Key points widget.

5. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

6. ### Busiest instances
   Ranked Markdown table — exactly `Instance | Share | Dominant wait | Peak`, the wait and
   its share in one cell, the Peak cell the dominant event's max (or p95, labelled), no rank
   column. Never a raw sample-count column, never a fifth column.

7. ### Load distribution
   1–2 sentences on concentration vs spread.

8. ### Dominant wait shapes
   Pressure shapes grouped across the cohort (by event, not by wait-event type), with the
   instances each points at.

9. **What would you like to do next?**
   Lead with "drill into <busiest instance>". HTML report option yes, **PDF option no**
   — no instance is chosen yet.
   ↑ Block 5. Always last.
```

For PLAIN profile, replace step 5 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. Blocks 1–4 and the closing menu are unchanged.

## Full response stack — charts off

```
1. ## Fleet workload — production (24 instances), 14:00–15:00 local

2. ### Key points
   | Metric              | Value                                          |
   |---------------------|------------------------------------------------|
   | Busiest instance    | pg-crm-3330@:9342 — 38% of all session load    |
   | Load concentration  | top 3 instances = 71% of all session load      |
   | Dominant shape      | I/O-bound (data-file reads) — 9 of 24 instances |
   | Outlier             | pg-billing-2 — elevated, running on CPU; peaked at ~4× its usual level |
   ↑ Two-column Markdown table. First visible ### block under the ## header.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. Scaffold sections (### Busiest instances, ### Load distribution,
   ### Dominant wait shapes). The ### Busiest instances ranking table is the
   primary content here — it replaces the ranking chart from the charts-on version.

5. **What would you like to do next?**
   Lead with "drill into <busiest instance>". HTML report option yes, **PDF option no**
   — no instance is chosen yet.
```

**Placement rule.** As everywhere (`SKILL.md` → *Response stack — fixed order*): `### Key points` → `### Key findings` → scaffold sections. Never a scaffold section before `### Key points`; never a `### Key observations` table in place of it.
