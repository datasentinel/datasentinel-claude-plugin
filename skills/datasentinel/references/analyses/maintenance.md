# Maintenance operations analysis

Investigation of the **in-progress and recent maintenance work** running against an instance — VACUUM, VACUUM FULL / CLUSTER (and `REPACK`, which replaces both from PostgreSQL 19), index build/rebuild (`CREATE INDEX` / `REINDEX`), ANALYZE, and COPY — and the cost it imposes on the database while it runs. *"Is vacuum still running?"*, *"how far along is the index rebuild?"*, *"what's that maintenance job hogging the disk?"*, *"why is autovacuum never finishing on this table?"*, *"is the CLUSTER going to be done soon?"*

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user asks about a **specific maintenance operation in flight** — *"is the VACUUM done?"*, *"how far has the reindex got?"*, *"what's the progress on the CLUSTER?"*
- The user asks **what maintenance is running right now** / *"is autovacuum keeping up?"* / *"anything chewing the disks in the background?"*
- A `real-time.md` or `workload.md` analysis surfaced a **long-running autovacuum/maintenance backend**, heavy I/O with no obvious query cause, or `IO` waits a background operation could explain — and the user wants to confirm it's maintenance and see how far along it is. This is a common entry point; you may already have the `get_current_sessions` / `get_workload` result — reuse it.
- The user reports a maintenance window overrunning, an `autovacuum` storm, or a manual `VACUUM FULL` / `REPACK` / `REINDEX` that "seems stuck".

If the user is asking about query slowness, locks between *application* statements, or general "what happened" with no maintenance angle, use `workload.md` / `real-time.md` instead. If they're asking whether *monitoring* (the Datasentinel agent) is healthy, that's `annotations.md`, not this. This file is the focused maintenance funnel.

## Hard requirement — `real_time_access`

The spine of this analysis is **`get_current_progress_operations`**, a live snapshot tool that requires `real_time_access = true` (see *Live snapshots* under *Tool reference* in `SKILL.md`; parameters in `references/tools.md`). Progress data comes from PostgreSQL's `pg_stat_progress_*` views, which only report on operations **currently executing** — there is no historical progress store.

**Coverage is the agent's, by major version**, and the gate reading depends on it: nothing at all is reported below PostgreSQL 12, VACUUM only on 12, VACUUM / CLUSTER–VACUUM FULL / index creation / ANALYZE from 13, COPY from 14 (a `COPY (query) TO` is never listed). The table is the `get_current_progress_operations` row in `references/tools.md`; read `version` from `get_instances` before reading an empty gate. On a covered version an empty list means nothing is running; on an older major it means **nothing visible**, and the historical signals below are the only evidence.

**On PostgreSQL 19 or later a `REPACK` is listed under an older name.** The agent reads the compatibility view `pg_stat_progress_cluster`, which 19 keeps beside the new `pg_stat_progress_repack`: a `REPACK` run appears with `op_type` `Cluster / Vacuum full`, its `command` translated to `CLUSTER` when it orders by an index and to `VACUUM FULL` otherwise. The row never says `REPACK` and never says `CONCURRENTLY`; only its `query` text does. Read `query` before naming the command or its lock profile (step 2 and the blocking check below), and name the operation as `query` writes it. The phase that view shows for a `REPACK (CONCURRENTLY)` while it is in its *catch-up* phase — applying the changes other sessions made during the copy, then waiting for the lock of the final swap — is not documented (catch-up is not in the view's phase list), so the `phase` of a concurrent run is never read as where it stands; its `heap_tuples_written` counts only the copy phases, never the changes applied in catch-up. On PostgreSQL 19 or later this paragraph holds over the tool's `context.sections` and `analysis_guide`: both were written for the compatibility view and describe `command` and `phase` as if every run were a `CLUSTER` or a `VACUUM FULL`.

- **`real_time_access = true`** → run the full funnel below.
- **`real_time_access = false`** → you cannot read live progress. Don't apologise at length or list the tool as something you wish you had; say in one line that live maintenance progress needs real-time access, then fall back to the **historical** signals that *are* available over a window: autovacuum/analyze counts and dead-tuple state from `get_top_tables` and `get_table_details`, and the wait/I/O footprint from `get_workload` / `get_system_metrics`. That historical fallback answers *"did maintenance run and was it expensive?"* — just not *"how far along is it right now?"*

## The funnel (the spine of this analysis)

Live path (`real_time_access = true`), in a deliberate order: **detect → quantify progress → attribute cost → corroborate.**

1. **`get_current_progress_operations`** — *detect*. What maintenance is running right now (VACUUM, VACUUM FULL/CLUSTER, CREATE INDEX/REINDEX, ANALYZE, COPY), on which relation, in which phase, and how far through. This is the gate; on a major the agent covers for that operation type, an empty list means nothing is running (the normal, healthy state — see below).
2. **`get_current_sessions`** — *attribute the backend*. Tie each operation to its backend: how long it's been running, whether it's an `autovacuum worker` or a user-issued manual command, and whether it is itself blocked or blocking others.
3. **`get_top_tables`** (by `n_dead_tup`, and `size`) — *quantify the target (logical)*. For a VACUUM, how much dead-tuple bloat justified it; for an index build, how big the table is. Explains *why* the operation is taking as long as it is.
4. **`get_system_metrics`** — *corroborate (host)*. Disk throughput, `iowait`, CPU — is the maintenance job actually saturating storage, or running comfortably within headroom? This is the line that separates *"it's slow but harmless"* from *"it's starving the application of I/O"*.

A **blocking check** rides alongside step 2: if the operation takes a relation-level lock that stalls application queries, call `get_current_blocking_sessions` to confirm and name the victims. **The lock profiles are different, and the wording must say which one applies:** `VACUUM FULL` / `CLUSTER`, and a `REPACK` without `CONCURRENTLY` (PostgreSQL 19 or later), take `ACCESS EXCLUSIVE` **on the table** — every read and write on it waits for the whole run; a `REPACK (CONCURRENTLY)` holds `SHARE UPDATE EXCLUSIVE` while it copies — reads and writes continue, an autovacuum skips the table, a manual `VACUUM`, an `ANALYZE`, any `CREATE INDEX` and most DDL on it wait — and takes `ACCESS EXCLUSIVE` only to swap the files at the end; while it waits for that lock, new queries on the table queue behind its request, so a concurrent run held at the swap by a long transaction blocks the application like a plain one; a non-`CONCURRENTLY` `REINDEX` takes `ACCESS EXCLUSIVE` **on the index** — reads and writes on the table that would use that index wait, and anything planning against it stalls; a plain `CREATE INDEX` takes only `SHARE` **on the table** — reads continue, writes wait. A plain `VACUUM` takes `SHARE UPDATE EXCLUSIVE`, which blocks no DML; its `truncating heap` phase briefly takes an `ACCESS EXCLUSIVE` it gives up as soon as a query wants the table. This is the single most important operational risk of manual maintenance and is worth surfacing prominently when present. The reverse case rides along too: a running operation that is itself the **victim** of a lock — a VACUUM waiting for its table, a `CREATE INDEX CONCURRENTLY` waiting out writers — is read from the same `get_current_blocking_sessions` result (see *Long-running ≠ stuck* below).

## How to read maintenance progress (read before interpreting)

- **An empty `get_current_progress_operations` is the normal state, not a finding** — on a major the agent covers (*Hard requirement* above). Most of the time no maintenance is running. Report it as one calm line ("no maintenance operations in progress") and pivot to the historical question if the user implied one (*"did autovacuum run recently?"* → `get_top_tables` autovacuum counts). Don't manufacture a problem from a quiet result — and don't read it as proof on PostgreSQL 12 (where only VACUUM is visible) or below 12 (where nothing is).
- **Progress is phase-based, not a single percentage.** Each operation reports its current **phase** plus phase-specific counters; estimate completion *within the current phase* from those, and name the phase. Don't invent a global "% done" the view doesn't provide. **The fields are the tool's, not the catalog's**: the agent converts block counts to bytes and ships ready-made integer percentages, so `heap_blks_scanned`, `blocks_done`, `sample_blks_total` or `num_dead_item_ids` never appear in a response — reading them is reading a column that isn't there. Every number is an integer: percentages are truncated (42.7 % arrives as `42`), sizes are bytes. Rough phase maps, in the tool's keys (`op_type` names the operation; `pid`, `seconds` since the transaction started, `state`, `wait_event_type` / `wait_event`, `query`, `database`, `relname`, `owner` are common to all):

  | `op_type` | Key phases (in order) | Progress fields to read |
  |---|---|---|
  | `Vacuum` | initializing → scanning heap → vacuuming indexes → vacuuming heap (the two alternate, one cycle per fill of the dead-item store) → cleaning up indexes → truncating heap → performing final cleanup | `scanned` / `vacuumed` bytes against `table_size`, with `scanned_pct` / `vacuumed_pct` ready-made; `index_vacuum_count` = index cycles **completed** so far; `num_dead_tuples` (kept under that name on every version — PG 17+ sources it from `num_dead_item_ids`), `max_dead_tuples` (PG 10–16 only; absent on 17+, not 0) |
  | `Cluster / Vacuum full` | initializing → seq scanning heap → index scanning heap → sorting tuples → writing new heap → swapping relation files → rebuilding index → performing final cleanup | `command` says `CLUSTER` or `VACUUM FULL` (`cluster_index_relid` is 0 for a plain `VACUUM FULL`; on PostgreSQL 19 or later a `REPACK` is reported under one of the two, and only `query` names it — *On PostgreSQL 19 or later* above); `scanned` / `scanned_pct` against `table_size` advance only in the seq-scanning phase; `heap_tuples_scanned`, `heap_tuples_written`. There is no tuple total: progress is the scan share, then the written count against the table's live rows |
  | `Index Creation` | initializing → waiting for writers before build → building index (+ access-method detail) → waiting for writers before validation → index validation: scanning index / sorting tuples / scanning table → waiting for old snapshots → waiting for readers before marking dead → waiting for readers before dropping (the `waiting for …` phases belong to `CONCURRENTLY` only) | `command` (`CREATE INDEX`, `CREATE INDEX CONCURRENTLY`, `REINDEX`, `REINDEX CONCURRENTLY`), `index_name`; `done_size` / `total_size` and `done_pct` are **per current phase**, as are `tuples_done` / `tuples_total`; `partitions_done` / `partitions_total` on a partitioned table; in a `waiting for …` phase, `lockers_done` / `lockers_total` and `current_locker_pid` — the pid being waited on, to look up in `get_current_sessions` |
  | `Analyze` | initializing → acquiring sample rows → acquiring inherited sample rows → computing statistics → computing extended statistics → finalizing analyze | `scanned_size` / `sample_size` bytes with `scanned_pct`; `ext_stats_computed` / `ext_stats_total`; `child_tables_done` / `child_tables_total` |
  | `Copy` | (no phase field) | `bytes_processed` / `bytes_total` with `processed_pct`; `tuples_processed`, `tuples_excluded` (rows dropped by a `WHERE`); `type` is the I/O source (`FILE`, `PROGRAM`, `PIPE`, `CALLBACK`). `bytes_total` is 0 — and `processed_pct` with it — whenever the total is unknown: `COPY FROM STDIN` (`PIPE`), `PROGRAM`, `CALLBACK` (a logical-replication table sync), and every `COPY TO`; then only `tuples_processed` is meaningful |

  The `analysis_guide` returned with the tool ships the authoritative phase/field semantics for the running operation — follow it over this summary table when they differ (the reading gate in `SKILL.md` applies).
- **Index cycles are counted, never totalled.** `index_vacuum_count` is the number of index-vacuum cycles *completed*; another cycle starts whenever the dead-item store fills again, so how many there will be is **unknowable** until the heap scan ends. Write *"index cycle 2 completed, heap 82 % scanned"* — never *"index pass 2 of 3"*, which asserts a total no view provides. A high count on one VACUUM (several cycles on a table that should need one) is the dead-item store being too small: `maintenance_work_mem` for a manual VACUUM, `autovacuum_work_mem` for a worker (capped at 1 GB before PG 17), each extra cycle re-reading every index in full.
- **Autovacuum vs manual changes the recommendation.** An `autovacuum worker` running is routine maintenance the system scheduled itself — the lever is autovacuum tuning (`autovacuum_vacuum_cost_limit`, `*_cost_delay`, per-table thresholds), not "kill it". A **manual** `VACUUM FULL` / `CLUSTER` / non-`CONCURRENTLY` `REPACK` holding `ACCESS EXCLUSIVE` on the table, or a non-`CONCURRENTLY` `REINDEX` holding it on the index, is operator-initiated and is the dangerous one — it blocks the relation's reads and writes (or everything that plans against that index) for its whole duration; a plain `CREATE INDEX` only holds writes (`SHARE`). Always read the backend (step 2) before recommending anything. Two autovacuum behaviours matter for the *"why is it never finishing?"* question: an ordinary autovacuum **cancels itself** when another session wants a conflicting lock on the table (DDL, `LOCK TABLE`, a manual `ANALYZE` or `VACUUM`, a `REPACK`), so a worker that keeps starting and never completes on one table is being killed by that traffic — look for the recurring `relname` across snapshots and the lock requester in `get_current_sessions`; a worker tagged `(to prevent wraparound)` in its `query` is **not** cancelled and will instead block that DDL until it finishes.
- **Long-running ≠ stuck.** A VACUUM that has been running for an hour on a multi-hundred-GB table with heavy dead-tuple bloat may be perfectly healthy. Distinguish *making steady progress* (fields advancing between snapshots — repeat the call) from *not advancing*. Four things a static row can mean, and one thing that never shows up as a row at all:
  - **A VACUUM waiting for its table lock has no progress row** — progress reporting starts once the heap is open, so a `VACUUM` queued behind an `ACCESS EXCLUSIVE` holder is invisible to this tool. Find it in `get_current_sessions` as a `Lock:relation` wait on a `VACUUM` / `autovacuum` backend. A row sitting at `scanned = 0` is a VACUUM that has *just* started, or one waiting for an **index** lock inside its first cycle — not the table-lock case.
  - **A `CONCURRENTLY` build in a `waiting for …` phase is waiting on sessions, not on I/O**: `lockers_total` says how many, `current_locker_pid` says which one right now — that pid's transaction (an idle-in-transaction session is the usual culprit) is what to show the user.
  - **Cost-based delay slows, it never freezes.** Autovacuum's `autovacuum_vacuum_cost_delay` (2 ms by default) throttles a worker to a steady trickle, so a worker's fields keep advancing, slowly; a manual `VACUUM` has `vacuum_cost_delay = 0` by default and is not throttled at all. Fields that are **completely static** across two snapshots are therefore a lock wait or a `waiting for …` phase, never "throttled" — **in the heap phases** (`scanning heap`, `vacuuming heap`). In `vacuuming indexes` and `cleaning up indexes` the row legitimately sits still for minutes: the tool returns no per-index progress, and `index_vacuum_count` moves only when a whole cycle ends, so a healthy VACUUM on a large table shows static heap fields through each index cycle. Static fields are diagnostic only in the heap phases; in the index phases read `wait_event_type` / `wait_event` on the row itself, which says whether it is working or waiting.
  - **A `BufferPin` wait on the row (`BufferCleanup` on PostgreSQL 19) is a cleanup-lock wait, not a lock wait.** `wait_event_type = BufferPin` — on 19, `wait_event = BufferCleanup` in the `Buffer` type, never the whole type, whose other three events are content locks — means the VACUUM wants a page another session keeps pinned — an open cursor, often inside an idle-in-transaction session. Nothing names the holder (pins are not in `pg_locks`, `pg_cursors` is session-local): infer it from the oldest transaction in `get_current_sessions` that was open before the wait began, and never look for a `Lock:relation` blocker, which does not exist here.
  - **A `REPACK (CONCURRENTLY)` (PostgreSQL 19 or later, named by `query`) that stays at `scanned = 0` and `heap_tuples_scanned = 0` is waiting, not stuck** (a `USING INDEX` run that reads through the index keeps `scanned` at 0 while `heap_tuples_scanned` advances: that one is working). Before it copies, it waits for every transaction that already holds a transaction ID to end, those started during the wait included, so this wait can outlast the longest transaction open when it started: show the sessions with an open transaction, oldest first, whether it began before or after the run (`xact_start` in `get_current_sessions`; which of them hold a transaction ID is not shown). Static after the copy, it is applying the changes made meanwhile or waiting for the lock of its final swap: read `wait_event_type` on the row and `get_current_blocking_sessions`.
  - When in doubt, take a second snapshot a short interval later and compare the fields.
- **A VACUUM can complete successfully and reclaim nothing — check the cleanup horizon before blaming the settings.** When the user's question is *"is autovacuum keeping up?"* and vacuums are running normally while dead tuples stay high, one candidate is an **old open transaction**: a row deleted after that transaction began is still visible to it, so VACUUM must leave it in place, reach its cleanup phase, report success, and free nothing. No `autovacuum_*` value changes that, and raising the cost limit against this cause just runs the fruitless passes faster.

  **This funnel can confirm it — but it cannot refute it, and the difference is the whole rule.** Step 2 already calls `get_current_sessions` to attribute the operation to its backend, so read the *same* result for the oldest transaction and for idle-in-transaction backends. An open transaction older than the vacuum's own start **confirms** an unproductive pass, and that is a finding you can act on.

  **Finding nothing there proves nothing.** A session is only one of four things that hold the cleanup horizon, and this skill can see one of them:

  | Holder | Visible here? |
  |---|---|
  | An open / idle-in-transaction **session** | **Yes** — step 2's `get_current_sessions`, which per `references/tools.md` returns *live active sessions* |
  | A **prepared transaction** (two-phase commit left uncommitted) | **No** — no tool exposes `pg_prepared_xacts` |
  | A **standby's feedback** holding `xmin` back — `hot_standby_feedback = on` relays the standby's oldest query to the primary through the walsender **while the standby is connected**, with or without a replication slot | **No** — the standby's `backend_xmin` is not exposed, and `hot_standby_feedback` is **not among the collected parameters** (`references/tools.md` → *Fields that are not what their name suggests*, the collected-parameters row), so whether feedback is even on has to be **asked** |
  | A **replication slot** holding `xmin` back — a physical slot **keeps the last `xmin` its standby fed back**, so it goes on holding the horizon after the standby disconnects, when the walsender's own `xmin` is gone with the connection (this is what an *abandoned slot* below means; a logical slot's `catalog_xmin` holds back catalog cleanup only, never a user table's) | **No** — *"slot and archiver status are not exposed by any tool"* (`references/analyses/replication.md`). A physical slot whose standby never sent feedback pins **WAL**, not the cleanup horizon |

  An abandoned slot or a long-running standby query is one of the most common real causes of *"vacuum runs and dead tuples never fall"*, and it leaves no session to find. So **never write "no old session, therefore not the horizon"** — that is the same unevidenced claim as asserting the horizon, with the sign flipped. Where the sessions come back clean and the pattern persists, say the horizon could not be confirmed *or* excluded, name the three holders you cannot see, and **flag them for an operator check** — the pattern `replication.md` already uses for the slot/archiver gap.

  **And don't rule out tuning while you're there.** *Vacuums happening, dead rows staying* is also what genuinely insufficient throughput looks like, and that **is** a settings problem — `autovacuum_vacuum_cost_limit`, `*_cost_delay`, and only then worker count: the cost limit is a **shared budget** split across all running workers, so adding workers without raising `autovacuum_vacuum_cost_limit` adds no throughput at all, it only spreads the same trickle over more tables. From PostgreSQL 19 the budget is shared inside one VACUUM too: its leader and parallel workers (a `VACUUM (PARALLEL n)`, or an autovacuum worker given `autovacuum_max_parallel_workers`) split one cost limit, so parallel workers no longer multiply the budget, and a throttled parallel VACUUM can run slower than the same command did on 18 — an upgrade effect, not a change in the table. A manual VACUUM is throttled only when `vacuum_cost_delay` is above 0 (0 by default, collected). **Quote the effective budget from the collected parameters, never the raw value:** `autovacuum_vacuum_cost_limit = -1` is its default and means *inherit `vacuum_cost_limit`* (200 by default), never "unlimited" or "unset", and an `autovacuum_vacuum_cost_delay` of -1 likewise inherits `vacuum_cost_delay` — and both are the **instance** values: a per-table `autovacuum_vacuum_cost_limit` / `autovacuum_vacuum_cost_delay` storage parameter replaces them for that table and takes its worker out of the shared budget, and only the table row's `reloptions` shows it (`references/analyses/tables.md` → *Autovacuum keeping up = dead tuples not growing unbounded*), so read it before offering the instance-wide raise as the lever; a key absent on PostgreSQL 18 or later is the collector gap in `references/tools.md` → *Fields that are not what their name suggests*, collected parameters. Until a holder is confirmed both stay candidates, so the honest output ranks them and names the evidence that would settle it, rather than picking one. The third pattern, *vacuums running too rarely*, is the scale-factor case owned by `references/analyses/tables.md`; the fourth, *a worker that keeps being cancelled* by conflicting locks, is the auto-cancel case under *Autovacuum vs manual* above.

  `references/analyses/locks.md` is the route **only** when the holder is also blocking something — its gate stops on a window without material lock waits, and a horizon-only session produces none.
- **Cost vs progress are different axes.** `get_current_progress_operations` answers *how far along*; `get_system_metrics` answers *how expensive*. A job can be 90% done and still saturating the disks for its final 10% — report both.
- **The per-tool `analysis_guide` wins** over the heuristics above when they conflict — `SKILL.md` → *Interpreting analytics responses*.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known.

2. **Check `real_time_access`.** If `false`, take the historical-fallback path described in *Hard requirement* above (one-line note + `get_top_tables` / `get_table_details` / `get_workload` over a confirmed window) and skip the live steps. If `true`, continue. The live tools take **no time window** and need no window confirmation — they query the agent directly, the same exception the real-time analysis documents (`references/analyses/real-time.md`; named in `SKILL.md` → *Confirm the time window* and in `references/tools.md`'s `utc_time` row). Any **windowed** call this funnel computes itself for the "now" case borrows that exception in full — computed from the current time in UTC, `utc_time = true`, never asked — except the `get_top_tables` previous-hour fallback, which stays local for the hourly-grid reason the real-time file gives. **This borrowing is a flagged exception** to the `SKILL.md` time-window rule, like `diag.md`'s.

3. **Gate — fire `get_current_progress_operations` first.** Read what's running.
   - **Empty list** → nothing is in progress. Report it in one line. If the user asked a historical question (*"did vacuum run last night?"*), pivot to the historical signals over a confirmed window (`get_top_tables` autovacuum/analyze counts, dead-tuple state) — that's a small `workload.md`-style detour, not this funnel. Arriving from `workload.md`'s cleanup-lock row, the wait is over: add that row's mechanism sentence and name no session. Otherwise stop here; don't run steps 4+ against an empty gate.
   - **One or more operations running** → continue.
   - **Arriving from a real-time/workload analysis** that already flagged a maintenance backend → you may already have `get_current_sessions` / `get_workload`; reuse it rather than re-fetching.

4. **Fire the attribution-and-cost batch in parallel** — one batch (within the parallel cap of 5):

   `get_current_sessions` · `get_current_blocking_sessions` · `get_top_tables` (by `n_dead_tup` + `size`) · `get_system_metrics`.

   **Fire `get_system_metrics` for both profiles.** It is restricted for PLAIN *output*, never for calling (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*). Dropping it would collapse the cost axis and leave only progress — this analysis would no longer be able to say whether the job is starving the application of I/O, which is the part a developer actually cares about. For a PLAIN-profile user, report the cost axis as a ladder-3 verdict (*"the cleanup job was using up the storage the application needed"* / *"it was running comfortably alongside your queries"*), with no throughput figures, no `iowait`, and no host chart.

   Include `get_current_blocking_sessions` whenever any running operation can take a strong relation lock (`VACUUM FULL`, `CLUSTER`, any `REPACK` — a concurrent one at its final swap —, non-`CONCURRENTLY` `REINDEX`, a `CREATE INDEX` holding writers) or can itself be waiting on one (a `CONCURRENTLY` build in a `waiting for …` phase, a VACUUM you suspect is queued behind a lock and therefore absent from the gate) — i.e. nearly always worth it. **Widen only the `get_top_tables` window to cover the `xx:59:59` hourly mark** (its table/index metrics are collected once per hour and stamped at `xx:59:59`; a narrow window returns no rows) — see the *Time-window rule for `get_top_tables` and `get_table_details`* in `references/tools.md`. The live tools need no window.

   Read each response's `context` (sections, then analysis_guide) before its `metrics` — the reading gate applies per call (see `SKILL.md`).

5. **If a job appears stalled**, take a second `get_current_progress_operations` snapshot a short interval later and compare the phase fields. Advancing fields = healthy long-running job; slowly advancing fields on an autovacuum worker with host headroom to spare = cost-delay throttling (a settings lever, not a fault); **completely static** fields in a heap phase = a lock wait (`get_current_blocking_sessions`, and the row's own `wait_event`) or a `CONCURRENTLY` build waiting out `current_locker_pid` — throttling never produces a static row, but an **index phase** does (no per-index progress is returned), so there the row's `wait_event` decides, not the fields (*Long-running ≠ stuck*). A VACUUM the user says is running but that the gate does not list is the lock-queued case: look for it in `get_current_sessions`.

6. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**, prose on the next line. Omit any section with nothing meaningful.

   ```markdown
   ## Maintenance analysis — <instance>, as of <HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### What's running
   The operation(s) in progress: type, target relation, phase, and how far through the current phase. The one-line answer to "is it running, and how far along?".

   ### Backend & origin
   Autovacuum worker vs manual command, how long it's been running, the issuing backend. Frames whether this is routine or operator-initiated.

   ### Lock impact  *(only if it holds a strong lock / is blocking)*
   Whether the operation is blocking application queries — name the lock level and the victims. The prominent risk line for VACUUM FULL / CLUSTER / non-CONCURRENTLY REPACK / non-CONCURRENT index builds, and for a `REPACK (CONCURRENTLY)` once it waits for its swap lock.

   ### Why it's taking this long
   Dead-tuple bloat / table size that justifies the duration (from get_top_tables) — making steady progress vs genuinely stuck.

   ### Host cost
   Disk throughput, iowait, CPU — is the job saturating storage or running within headroom. Separates "slow but harmless" from "starving the application".
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: translate the maintenance jargon in every line — `VACUUM` → *"dead-row cleanup"*, `VACUUM FULL` / `CLUSTER` / `REPACK` → *"full table rewrite (locks the table)"*, `REPACK (CONCURRENTLY)` → *"online table rewrite (locks the table only for its last step)"*, `REINDEX` → *"rebuilding an index"*, `ANALYZE` → *"refreshing the query planner's statistics"*, `autovacuum worker` → *"automatic background cleanup"*, `n_dead_tup` → *"dead rows awaiting cleanup"*, `ACCESS EXCLUSIVE` lock → *"a lock that blocks all reads and writes on the table"*, `iowait` → *"time the server waited on storage"*. TECHNICAL keeps the raw terms.

7. **Offer next steps** — 2–4 concrete options tied to what the funnel showed:
   - Repeat the progress snapshot in a few minutes to confirm the counters are advancing (the maintenance equivalent of the real-time "repeat the snapshot" option) — especially when a job looked possibly-stalled.
   - If a manual `VACUUM FULL` / `CLUSTER` / non-`CONCURRENTLY` `REPACK` / non-`CONCURRENTLY` reindex is blocking the application → note the online alternatives (`REINDEX … CONCURRENTLY`; for the table, `REPACK (CONCURRENTLY)` on PostgreSQL 19 or later, `pg_repack` before) for next time, each with its prerequisite and the free disk it needs (`references/communication-style-technical.md` → *State the cost when there is one*), and that cancelling releases the lock. Don't instruct a cancel; surface it as the operator's decision — and when the operation is a `CREATE INDEX CONCURRENTLY` or `REINDEX … CONCURRENTLY`, say that cancelling it leaves an **invalid index** behind (`_ccnew`-suffixed for a reindex) that has to be dropped before the build is retried, or it keeps costing every write. **TECHNICAL wording** — for a PLAIN-profile user, name neither the alternatives nor the cancel: say the operator has online ways to do the same work without blocking the application, and route the decision to them (`references/communication-style-plain.md` → *DBA-owned operations — escalate, never instruct*).
   - If an `autovacuum worker` is the source and bloat is recurring → suggest reviewing autovacuum tuning (cost limit/delay, per-table thresholds) via `get_postgresql_metrics` parameter inspection. **TECHNICAL wording** — for a PLAIN-profile user, lead with the application-side angle (what write pattern drives the recurring churn) and escalate the tuning review without parameter names (same ownership rule as above).
   - Drill into the targeted table's bloat and index footprint (`get_table_details`) to decide whether the maintenance is addressing the root cause. The progress row's `owner` is the table's schema: pass it as `schemaname` here (as `schema` on the live table check below) and write the table qualified, per *Single-table tools* in `references/tools.md`; no schema question.
   - After a VACUUM completes — or to verify one actually reclaimed space — offer the live table check on the target table (*Live table check* in `references/analyses/tables.md`) for the helper's bloat estimate as of now rather than the last hourly sample; on this live path `real_time_access` is already `true`, so the option is always available here.
   - Both standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*).

## Charts

Charts sit in block 3 of the Response stack (after the Key points widget, before the textual summary — see `SKILL.md`). **Don't emit a chart `show_widget` call before the Key points widget.** For the maintenance funnel, convey the following — **pick the most relevant chart type for each** (see *When and how* in `references/visualization.md`; don't default to one type):

- Progress of the running operation through its current phase — a progress/gauge or single horizontal bar (`scanned_pct`, `done_pct`, `processed_pct`, or `scanned` against `table_size`, from `get_current_progress_operations` — the tool's keys, per the phase table above).
- Dead-tuple bloat of the targeted table(s), or table size for an index build (from `get_top_tables`).
- Host disk throughput and `iowait` over the recent window (from `get_system_metrics`) — the cost story.

Charts can be thin here: a single running VACUUM legitimately yields one progress bar plus one host-cost line, and an empty gate yields none (there's nothing to chart — the no-maintenance result is prose, not a forced chart). Cap at 4 charts per response; offer the rest as follow-ups.

## Full response stack — worked example (TECHNICAL, charts on)

```
1. ## Maintenance analysis — pg-crm-3330@:9342, as of 14:37 local

2. show_widget call — Key points metric cards (single call, 4 cards):
     "Running — autovacuum VACUUM on orders — phase: vacuuming indexes"
     "Progress — heap 82% scanned — index cycle 2 completed"
     "Origin — autovacuum worker — running 41 min"
     "Host cost — iowait 28%, 180 MB/s read — within headroom"
   ↑ Block 2. First widget call. MUST precede any chart. "cycle 2 completed",
     never "pass 2 of 3": the total number of index cycles is not knowable.

3. show_widget — Horizontal bar / gauge: heap scanned vs table size (scanned_pct)
4. show_widget — Bar: dead tuples by table (orders dominant)
5. show_widget — Line: host disk throughput + iowait over recent window
   ↑ Block 3. Up to 4 charts.

6. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

7. ### What's running
   An autovacuum VACUUM on orders, in the "vacuuming indexes" phase, 82% through the heap scan; two index cycles completed so far (a third is under way).

8. ### Backend & origin
   Autovacuum worker, not a manual command; running 41 min — long but consistent with the table's bloat.

9. ### Lock impact
   Plain VACUUM takes only SHARE UPDATE EXCLUSIVE — no application queries blocked; the brief exclusive lock of its final "truncating heap" phase yields to any query that wants the table. (Section present because the user asked "is it blocking anything?"; otherwise omitted.)

10. ### Why it's taking this long
    orders carries 38M dead tuples (~6 GB) — the duration is justified: the heap fields sat still between the two snapshots because an index cycle was running, which is expected in that phase, and the row's wait event showed no lock wait. Two completed index cycles on one pass say the worker's dead-item store filled twice: autovacuum_work_mem is small for this table.

11. ### Host cost
    iowait 28%, 180 MB/s read — storage has headroom; the job is not starving the application.

12. **What would you like to do next?**
    Include "repeat the progress snapshot in a few minutes" as one option.
```

For PLAIN profile, replace step 6 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. Blocks 1–3 and the closing menu are unchanged in shape.

## Full response stack — charts off

```
1. ## Maintenance analysis — pg-crm-3330@:9342, as of 14:37 local

2. ### Key points
   | Metric      | Value                                                  |
   |-------------|--------------------------------------------------------|
   | Running     | autovacuum VACUUM on orders — phase: vacuuming indexes  |
   | Progress    | heap 82% scanned — index cycle 2 completed             |
   | Origin      | autovacuum worker — running 41 min                     |
   | Host cost   | iowait 28%, 180 MB/s read — within headroom            |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### What's running
   One-line answer.

5. Scaffold sections (### Backend & origin, ### Lock impact,
   ### Why it's taking this long, ### Host cost).
   Where a chart would have sat, embed an inline `### Key observations`
   fallback table inside the relevant section (see *Chart fallback* in `references/visualization.md`).

6. **What would you like to do next?**
   Include "repeat the progress snapshot in a few minutes" as one option.
```

**Empty-gate response (no maintenance running) — charts off or on, both profiles.** When `get_current_progress_operations` returns nothing, there is no funnel to run and no chart to draw. The whole response collapses to: the `##` header, a one-line `### Key points` (single row — *"Maintenance — none in progress — instance is not running any VACUUM/index/ANALYZE/COPY right now"*), one calm sentence confirming the quiet state, and — only if the user implied a historical question — an offer to check recent autovacuum activity over a window. Don't pad an empty result into a full scaffold. On PostgreSQL 12 the row and the sentence say *"no VACUUM in progress — index builds, ANALYZE and COPY are not visible on this version"*; below 12 the gate is not evidence at all, and the response says so and goes straight to the historical signals.

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*).
