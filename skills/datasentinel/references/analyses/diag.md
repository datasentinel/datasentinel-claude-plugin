# Diagnostic analysis (something is wrong — find the root cause)

Problem-driven triage of a single instance: the user reports that **something is wrong** —
*"the database is down/slow"*, *"users can't connect"*, *"we're getting too many connections
errors"*, *"the disk is filling up"*, *"prod-db is on fire"*, *"queries are hanging"*,
*"what's wrong with crm-db?"*, *"diagnose the incident on billing-db"* — and the cause is **not yet
known**. This analysis casts a wide net across the candidate subsystems, localizes the failing one,
and routes to the matching deep-dive.

This file covers the procedure and the output shape. Cross-cutting rules (identifier suppression,
charts, next-step menu, profile style) live in the main `SKILL.md` and the other reference files —
don't restate them here, just follow them.

## Contents

- When to use this — and how it differs from `real-time.md`
- Special rule: time orientation
- Procedure
- Charts
- Full response stack — worked example (TECHNICAL, charts on)
- Full response stack — charts off

## When to use this — and how it differs from `real-time.md`

- **`real-time.md`** answers a *neutral* question — *"what's happening right now?"*, *"is it under
  load?"* — with no stated problem. It produces a **snapshot summary**.
- **`diag.md`** answers a *problem* — there is a symptom or an incident and the user wants the
  **cause**. It produces a **diagnosis**: a ranked verdict plus a hand-off to the deep-dive for the
  leading cause.

Use `diag` whenever the request names or implies a fault/symptom and doesn't already point at one
subsystem. If the user already knows the angle (*"is it disk-bound?"* → `io.md`; *"is the host
swapping?"* → `system.md`; *"why is this query slow?"* → `query.md`), go straight to that file —
`diag` is for *"I don't know what's wrong, find it."*

If the user says something is wrong **somewhere across the fleet** but hasn't named an instance,
run `fleet.md` first to find the hot/affected instance, then `diag` on it.

## Special rule: time orientation

Default is **now** — the problem is happening — unless the request carries a past time, given now or inherited: a menu line or a drill-down that continues an analysis over a confirmed window (*the diagnostic analysis over this window*, the hand-off in `annotations.md`) is the pinned-past-time case below, with that window, and asks nothing. The now case shares `real-time.md`'s no-window exception:
live calls take no window, and the windowed calls use a **short trailing window computed from the
current time, in UTC** (`utc_time = true`) — use the **last 15 minutes** so rates and percentiles
(connection peaks, WAL growth, wait mix) are meaningful rather than a single instant. Do **not** ask
the user for a window in the now case. This is a **borrowed exception**, flagged here as
`SKILL.md` requires: the rule and its own local-hour carve-out for `get_top_tables` belong to
`references/analyses/real-time.md`, and the `utc_time` row of *Shared required parameters* in
`references/tools.md` names this file as one of its two borrowers.

If the user pins the problem to a **past** time (*"it happened around 02:00"*), confirm that window — unless it is inherited (above), which needs no confirmation —
(≤ 24 h, local time unless they say UTC) and run the **windowed** tools over it — the live tools
can't see the past, so skip them and say so. Plain past *slowness* never reaches this file by
routing — *"why was it slow this morning?"* is `workload.md`; the rule lives in `SKILL.md` →
*Disambiguation rules*, don't restate it here.

**Snapshot caveat for past-mode filesystem checks.** The `file_systems` section of
`get_system_metrics` is a *latest-state* snapshot (per-mount total/used/free/percent as of now), not
windowed history. In past mode it shows the mounts as they are **now**, not as they were during the
incident — a currently-healthy mount does **not** rule out a disk-full at the time. For the
historical signal, lean on `get_annotations` (crash / disk-full / collection errors in the window)
and the windowed WAL growth (`wal_files`/`wal_size` from `get_postgresql_metrics`, whose flat keys read
`wal_files_p95`, `wal_size_max` and so on; the `wal_size` of `get_instances` is a different metric, the WAL
volume generated), and say which you're reading. Corollary for
both modes: a single snapshot carries no fill *rate* — "94% full" is knowable, "full in N hours" is
not; don't forecast time-to-full from it.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't
   already known. For a "something's wrong across production" request with no named instance, run
   `fleet.md` first, then return here for the instance it surfaces. While here, note the instance's
   **`start_time` / `uptime`** from `get_instances` — a restart at or near the symptom onset is
   itself a leading diagnostic signal (see the *Instance restarted* row in the differential); don't
   re-call `get_instances` just for this if the data is already in hand from instance selection.

2. **Capture the symptom — one short question, only if nothing was given.** If the user already
   described the symptom (*"too many connections"*, *"disk full"*, *"everything hangs"*), skip the
   question. Otherwise ask one line: *"What are you seeing — errors, slowness, can't connect, a disk
   alert — and since when?"* The symptom **orders** the differential (which cause to check first);
   it does **not** narrow the sweep — always run the full triage batch, because the reported symptom
   is often downstream of the real cause.

3. **Fire the triage batch.** Cast the net across every candidate subsystem. The full sweep is up
   to nine tools — more than the parallel cap of 5 (`SKILL.md` → *Parallel tool calls*) — so fire it
   as **two consecutive batches**: first the five core windowed tools (`get_workload`,
   `get_postgresql_metrics`, `get_system_metrics`, `get_blocking_scenarios`,
   `get_replication_metrics`), then, without pausing for user input, `get_annotations` plus the live
   tools (when available). Don't interpret or write anything between the batches — the sweep is one
   action.

   **The sweep is identical for both profiles.** Three of the five core tools
   (`get_postgresql_metrics`, `get_system_metrics`, `get_replication_metrics`) are restricted for
   PLAIN *output* — never for calling (`SKILL.md` → *Infrastructure metrics — PLAIN
   restriction*). Narrowing the batch by profile would make disk-full, connection saturation, and
   stalled replay undetectable, which is the opposite of what this analysis is for. Diagnose with
   everything; report per profile.

   **Windowed (always — over the trailing 15-min window, or the confirmed past window):**

   | Tool | What it rules in/out |
   |---|---|
   | `get_postgresql_metrics` | **Session limit** (`connections_p95` vs `max_connections` — `connections_*` is every backend connected to a database, with no client/background split, and the refusal point sits **below** `max_connections` by the reserved slots, which are not collected; the `connections_*` row of *Fields that are not what their name suggests* in `references/tools.md` has the exact reading), **WAL filesystem fill** (`wal_fs_used`/`wal_fs_total`, `wal_files`, `wal_size` — the directory footprint), **checkpoint/WAL pressure** (`checkpoints_req` vs `checkpoints_timed` — same keys on every version, and on every version the timed count also includes checkpoints *skipped* for lack of WAL activity, per the same *Fields* table), **temp spill** (`temp_files`/`temp_bytes`), **rollback rate** (`xact_rollback` — *every* rollback: explicit `ROLLBACK`, statement errors, timeouts, deadlocks alike; it is not an error rate and not a deadlock count), and any **changed parameters** |
   | `get_system_metrics` | **Host exhaustion** — CPU saturation, memory pressure, swapping, disk-I/O saturation — **and filesystem capacity** (`file_systems` section: any mount near full, e.g. data or `/pg_wal`) |
   | `get_workload` | The **dominant wait class** right now (Lock / IO / LWLock / IPC / Client, plus the platform's `CPU` bucket — `CPU:CPU` is not a PostgreSQL wait event but the collector's name for an active backend running on CPU (`wait_event IS NULL`), and there is no `WAL` type: WAL pressure is read by *event* across IO, LWLock and IPC, per *Wait-event names — spelling by version* in `references/tools.md`) — the single best pointer to *direction* |
   | `get_blocking_scenarios` | **Lock contention** — blocking chains over the window |
   | `get_replication_metrics` | **Replication lag** — a lagging/stalled standby (outgoing: write/replay lag, unreplayed WAL backlog) or this node falling behind as a standby (incoming: replay backlog/delay, replay paused) |
   | `get_annotations` | **Monitoring/agent errors** (connection refused, collection failure, timeouts) that coincide with the incident — they reveal a crash / OOM / disk-full, or tell you the "problem" is actually a monitoring gap, not the database |

   **Live (only if `real_time_access = true` — fire alongside the windowed batch):**

   | Tool | What it rules in/out |
   |---|---|
   | `get_current_sessions` | Live backend count vs limit — the **only** place the `client backend` rows can be counted apart from autovacuum workers, parallel workers and WAL senders, which have their own slot pools (WAL senders from PostgreSQL 12) and never consume a client slot — **longest-running active queries**, **idle-in-transaction** pileups **and the oldest transaction's age** (read it from `xact_start` / `state_change`, never from `seconds`, which is the age of the last statement: a single ancient idle-in-transaction session *can* pin the xmin horizon — it does when it has written, or runs above READ COMMITTED — and always keeps its locks, so vacuum may be unable to clean, bloat grows, and its locks persist), per-app/user breakdown. An autovacuum row whose query text ends in **`(to prevent wraparound)`** is the anti-wraparound worker — this row, not the progress list, is where it shows |
   | `get_current_blocking_sessions` | The **live** blocking chain and its root holder |
   | `get_current_progress_operations` | **Runaway maintenance** — a long `VACUUM` (anti-wraparound or not: the progress row never says which, the suffix on the `get_current_sessions` row does), a `VACUUM FULL`/`CLUSTER`/`REPACK` holding locks (on PostgreSQL 19 or later a `REPACK` is listed as `CLUSTER` or `VACUUM FULL`; its `query` names it). Coverage is the agent's and grows with the major version (nothing below PostgreSQL 12, VACUUM only on 12, COPY from 14 — the per-tool row in `references/tools.md`), so an empty list on an old major is "not visible", never "nothing running" |

   If `real_time_access = false`, skip the live calls **silently** (don't mention or apologise for
   them) and diagnose from the windowed signals; note in the output that live session/blocking detail
   wasn't available.

4. **Apply the reading gate to every response before interpreting it.** As each call returns, read
   its `context` — `sections` first, then `analysis_guide` — *before* its `metrics`. The gate is per
   call (see *Interpreting analytics responses* in `SKILL.md`); don't write the verdict until you've
   read the `analysis_guide` of every response you're about to interpret.

5. **Run the differential.** Map the signals to a root cause, then pick the **leading** one (or
   *"multiple contributing"* / *"no current problem found"*). Each row names where to confirm/drill.

   | What the signals show | Likely root cause | Confirm / hand off to |
   |---|---|---|
   | `connections_p95` at/near `max_connections`; many idle-in-transaction backends live | **Connection saturation** — leak, idle-in-transaction pileup, or undersized pool. The refusal point is **not** `max_connections`: ordinary clients are refused at `max_connections − superuser_reserved_connections` (3 by default) `− reserved_connections` (PostgreSQL 16+, 0 by default) — *"remaining connection slots are reserved for non-replication superuser connections"* (PostgreSQL 13–15; from 16 the message is *"... for roles with the SUPERUSER attribute"* for the superuser band and *"... for roles with privileges of the "pg_use_reserved_connections" role"* for the `reserved_connections` band) — and *"sorry, too many clients already"* once every slot is taken, superuser or not (that check runs before any role check). Neither reserved parameter is collected, so state the ceiling as "`max_connections` minus the reserved slots" and ask for the reserved values when the exact headroom matters | live session breakdown by app/state (count the `client backend` rows — background processes, autovacuum, parallel workers and WAL senders don't use client slots); review pooling / `max_connections`. Even **one very old** idle-in-transaction session matters *without* saturation — it always holds its locks, and it pins the xmin horizon when it has written or runs above READ COMMITTED (then vacuum can't clean and bloat grows); flag its age (`xact_start`, never `seconds`) and application. The remedy is `idle_in_transaction_session_timeout` (or `transaction_timeout`, PostgreSQL 17+) on the application's connections, and releasing a holder now takes a terminate, not a cancel (`references/analyses/locks.md` → *Cancel or terminate — what actually releases a holder*) — `statement_timeout` **never** fires on an idle session |
   | A filesystem near full in `get_system_metrics` `file_systems` (high `percent`, low `free`) — data mount or `/pg_wal` | **Filesystem full / nearly full** — imminent write failures or a stalled instance. What a full disk does: a full `pg_wal` makes the server **PANIC and shut down** the moment it cannot write WAL, with **no committed data lost** (the WAL already fsynced is intact), and it **cannot come back until space is freed on that same filesystem**. Redo itself writes no WAL, but recovery ends with a checkpoint that must be written, and the server needs a fresh segment soon after, so a restart on a still-full mount fails again — during startup, or as often a minute or so after it has reported itself ready — and a service manager that keeps restarting it turns that into a crash loop; an instance that came back up is not an instance that is fixed. The first step is to free space on the full mount (the one holding `pg_wal`, which is the data mount when `pg_wal` has no filesystem of its own), **never** by deleting files under `pg_wal`. Restarting comes after that, and the retention cause is the next row's to find. A full data filesystem fails the statement that needed the space with an *out of space* error and is **not corruption** — say which failure the mount implies, not "the database is corrupted" | which mount, and whether it's the data or WAL filesystem; cross-check WAL growth below. Mind the *snapshot caveat* (time orientation section): the section reflects *now*, carries no fill rate, and in past mode can't rule disk-full in or out |
   | `wal_fs_used` approaching `wal_fs_total`; `wal_files`/`wal_size` climbing | **WAL filesystem filling** — segments retained past checkpoint recycling: an inactive or lagging **replication slot** (a slot holds every segment since its `restart_lsn`, without limit unless `max_slot_wal_keep_size` is set — it is `-1` by default), a **failing `archive_command`** (an unarchived segment is never recycled), or a large **`wal_keep_size`**. Checkpoint spacing is **not** a cause here: `max_wal_size` is a soft target that bounds the footprint only when nothing pins the segments, so "checkpoints too infrequent" explains a footprint near `max_wal_size`, never one growing past it | `checkpoints_req` vs `checkpoints_timed` (frequent requested checkpoints say the instance is *generating* heavily; whether `max_wal_size` is their trigger is `wal.md`'s interval test, which needs that file's `wal_bytes` ranking for the rate — the sweep does not run it. A footprint well above `max_wal_size` says something is *retaining*); instance `type` (primary?); `get_replication_metrics` (a lagging standby — its *write* lag is what pins segments on the primary, a *replay*-only lag leaves them on the standby's own disk); annotations; the `file_systems` mount for `/pg_wal`. **Slot and archiver status are not exposed by any tool, and `wal_keep_size` / `max_slot_wal_keep_size` are not among the collected parameters — hand the operator the exact checks:** `pg_replication_slots.wal_status` (`reserved` / `extended` / `unreserved` / `lost`) and `safe_wal_size`, `pg_stat_archiver.failed_count` / `last_failed_wal`, and the two parameters' current values. Once localised, the two causes split: **retention** (slot, standby, archiver) → `references/analyses/replication.md`; **generation** (the instance producing WAL faster than checkpoints recycle it, footprint at about `max_wal_size`) → `references/analyses/wal.md`, which attributes the volume to statements — TECHNICAL only, so for a PLAIN report the outcome as a verdict here instead |
   | `get_replication_metrics` shows a standby with high `replay_lag`/`write_lag` or growing `diff_wal_replayed` (outgoing), or high `wal_size_replay`/`delay_replay` or `wal_replay_paused = true` (incoming; `delay_replay` is 0 once the standby has caught up, so any non-zero value is real lateness and not an idle-primary artefact; the converse does not hold — a zero `incoming` row on a standby is *no lag measured*, not *caught up* (it is also what an archive-fed standby with no walreceiver reports), so the sweep's *Ruled out* line may not call replication healthy on that row alone (`references/tools.md` → *Fields that are not what their name suggests*, the `delay_replay` row); `wal_replay_paused` is `pg_is_wal_replay_paused()`, the pause **requested** — on PostgreSQL 14+ replay may still be finishing the record in hand, so write "paused (or pause requested)") | **Replication lag / stalled replay** — a standby falling behind, or replay paused | → `references/analyses/replication.md` (reuse this `get_replication_metrics` result as its gate); correlate with WAL filesystem fill above; slot/network/standby health is operator-side |
   | Disk I/O saturated (high read/write times); `DataFileRead`/`DataFileWrite` waits dominant | **I/O-bound storage** | → `references/analyses/io.md` |
   | Host CPU near 100% / memory exhausted / swapping | **Host resource exhaustion** | → `references/analyses/system.md` |
   | `Lock:*` waits + blocking chains present (live holder identified) | **Lock contention** | → `references/analyses/locks.md` (chain reconstruction over the window; it drills into the holder via `query.md`); live blocking detail |
   | One/few long-running active queries (high `seconds`), the `CPU` bucket dominant (`CPU:CPU` — the platform's pseudo-event for a session running on CPU; it describes the *sessions*, not the *host*, so "running on CPU" rather than proven CPU-bound: `get_system_metrics` settles that), a single top query dominating load | **Runaway / heavy query** | → `references/analyses/query.md` |
   | An autovacuum row tagged `(to prevent wraparound)` in `get_current_sessions`, or a `VACUUM FULL`/`CLUSTER`/`REPACK` holding locks/disk in the progress list | **Maintenance operation** | → `references/analyses/maintenance.md` |
   | `temp_files`/`temp_bytes` spiking + temp-file waits (`IO:BufFileRead`/`IO:BufFileWrite` on PostgreSQL ≤ 16, `IO:BuffileRead`/`IO:BuffileWrite` on 17+ — match case-insensitively, `references/tools.md` → *Wait-event names — spelling by version*) | **`work_mem` spill** | → `references/analyses/query.md` |
   | High `xact_rollback` rate | **Application errors / deadlocks / timeouts** — `xact_rollback` counts every rollback, so it cannot tell a deliberate `ROLLBACK` from an error from a deadlock; PostgreSQL keeps deadlocks apart in `pg_stat_database.deadlocks`, which no tool returns | inspect blocking for deadlocks (a deadlock aborts **one transaction** with error `40P01` after `deadlock_timeout` — the session survives and the application retries; it never appears as a long blocking chain); app-side review; the operator reads `pg_stat_database.deadlocks` to confirm or exclude deadlocks |
   | Annotation errors / metric gaps coincide with the incident window | **Crash / OOM / disk-full, or a monitoring incident** (maybe not a DB fault at all) | → `references/analyses/annotations.md` |
   | `uptime` short / `start_time` at or near the symptom onset (from `get_instances`, already in hand) | **Instance restarted** — crash (OOM, disk-full) or a planned restart; the disconnections/outage *were* the symptom. A post-restart instance can pass the whole sweep looking healthy — a clean sweep does **not** rule this out | `get_annotations` for the crash/collection gap; host memory around the restart; whether it was operator-initiated. **Counter-reset rule:** a **clean** shutdown and restart *keeps* the cumulative `pg_stat_*` counters (they are written to disk at shutdown and read back); only a **crash, an immediate shutdown, or a start in recovery** zeroes them. **The platform cannot show that reset**: the agent ships per-cycle deltas and clamps a reset inside a cycle to 0 (the `analysis_guide` says so), and no tool returns `stats_reset`. So read a crash from `start_time` plus the collection gap in `get_annotations` and the host memory around it, never from the counters, and don't interpret a rate across the restart. The operator's confirming check is `pg_stat_database.stats_reset`: at `start_time` = reset on crash, older = clean restart or a manual `pg_stat_reset()` |
   | `get_postgresql_metrics` lists parameters **changed** during or shortly before the window | **Configuration change** — a GUC change (memory, connections, planner, autovacuum) can shift behaviour the moment it lands | correlate the change time with symptom onset; → `references/analyses/compare.md` (before vs after the change) for the behavioural half, and → `references/analyses/config.md` (TECHNICAL only) for the parameter half — what changed, whether a restart makes it effective, and what else in the set it interacts with; operator review of what changed and why |
   | `Client:ClientRead`/`ClientWrite` dominate the wait mix while host, I/O, and locks are nominal | **Application/network stall** — the database is waiting on the client. `ClientRead` is the backend waiting for the client to **send** (the next statement, the next `COPY FROM` chunk, a slow round-trip — client think-time or request latency); `ClientWrite` is the backend waiting for the client to **consume results** (a slow reader, a saturated link). Either way the fault is app-side or on the network between them | live sessions per app (which application's sessions accumulate client waits, and whether they sit mid-transaction); app/network review — say plainly that the database side is healthy |
   | The symptom is *relative* (*"slower than yesterday"*, *"since the deploy"*) and the sweep shows a load/wait shape but no acute fault | **Workload regression vs a baseline** | → `references/analyses/compare.md` (baseline window vs problem window on this instance) |
   | **All (or nearly all) tools return empty**, or data stops partway through the window — especially with a down / can't-connect symptom | **Instance down or collection stopped** — empty ≠ healthy; never report "no problem" from an empty sweep | `last_collection_time` from `get_instances` (far behind *now* = collection stopped); `get_annotations` for crash / OOM / connection-refused events; → operator check on the instance/agent |
   | Every subsystem **has data** and looks healthy | **No current problem detected** — transient or already recovered | re-run `diag` shortly, or run `workload.md` over the reported window |

6. **Synthesise — verdict first.** Each section title is a **Markdown `###` heading on its own
   line**, prose on the next line. Omit sections with nothing to report.

   ```markdown
   ## Diagnostic — <instance>, as of <HH:MM> local   (or <HH:MM>–<HH:MM> for a past window)

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory
   rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Verdict
   The leading root cause in 1–3 sentences: what is wrong, the evidence that points to it, and the
   single most important next step. If several causes contribute, rank them. If nothing is wrong,
   say so plainly — don't manufacture a problem.

   ### Evidence
   Only the subsystems that matter, grouped and labelled (Connections · WAL/disk · Host · Locks &
   blocking · Queries · Maintenance · Monitoring). One or two lines each, tied to the numbers.

   ### Ruled out
   One line listing the subsystems checked and found healthy — so the user can see the sweep was
   complete and trust the verdict.

   ### Recommended next step
   The drill-down that confirms or fixes the leading cause (the hand-off from the differential),
   plus any urgent operator-side action the data implies (e.g. "the WAL filesystem is ~98% full —
   the standby/replication slot needs checking before pg_wal exhausts the volume").
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: agent/PostgreSQL jargon translated in every line, and the *Verdict* becomes section 1. The TECHNICAL rendering of the same content is the paragraph above.

   **PLAIN — infrastructure findings are verdicts.** Most of what this triage rules in or out
   comes from the three restricted tools, so this is the analysis where the distinction bites hardest.
   A host, connection-limit, WAL-filesystem, checkpoint, or replication finding is written from the
   ladders in `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not
   measurement*: no percentages, no counts, no filesystem figures, no lag seconds, no field or GUC
   names, and no charts from those tools. The verdict still leads the response when it is the answer —
   *"the server ran out of capacity"* is exactly what a developer needs to hear, and the hand-off to a
   deep-dive is unchanged. The hand-offs that change: a host, replication, WAL-generation, or
   configuration cause routes a PLAIN-profile user to `workload.md` / `io.md` / `compare.md` rather than to
   `system.md` / `replication.md` / `wal.md` / `config.md`, which are TECHNICAL-only. For the
   configuration case that redirect is stricter than the others — `config.md`'s entry gate forbids
   naming a parameter at all, so the verdict says a server setting changed, never which one.

7. **Offer next steps** — 2–4 options tied to the verdict:
   1. **The deep-dive for the leading cause** (the hand-off from step 5) — the primary option.
   2. If the cause is unclear or transient → **re-run the diagnostic in a few minutes**, or analyse
      the reported past window with `workload.md`.
   3. Generate a PDF report for the period (generated by the Datasentinel platform) — always keep this in the menu.
   4. Generate the assistant-built report — a standing option (`SKILL.md` → *The closing-block invariant*).

## Charts

When charts are on, they sit in block 3 of the Response stack (after the Key points
metric-card widget, before the textual summary). **Do not emit a chart `show_widget` call without
having emitted the Key points widget first.** For a diagnostic, the most useful charts visualize the
*leading* cause and the headline pressure — pick the most relevant (see *When and how* in
`references/visualization.md`):

- Active sessions by wait event / wait class (from `get_workload`) — categorical wait-class palette.
- Connections vs `max_connections` (severity palette — green→amber→red as the ratio nears 1; label the ceiling as "max_connections minus reserved slots" when the reserved count is known, since ordinary clients are refused before the ratio reaches 1).
- WAL filesystem used vs total, or `wal_files`/`wal_size` growth (severity palette).
- Host CPU / memory / swap, or disk I/O (severity palette) — whichever the verdict implicates.

Cap at 4 charts per response; offer additional ones as a follow-up.

## Full response stack — worked example (TECHNICAL, charts on)

Same shape as the `real-time.md` stack — read that one first if you haven't. The diagnostic
differences are the verdict-first body and the "ruled out" line.

```
1. ## Diagnostic — pg-crm-3330@:9342, as of 14:37 local

2. show_widget call — Key points metric cards (single call, 3–6 cards):
     "Verdict — Connection saturation — 297 / 300 backends (the last 3 reserved by default)"
     "Idle-in-transaction — 142 backends — oldest 23 min"
     "Top app — billing-worker — 198 of 297 connections"
     "Host / WAL / I/O — all nominal"
   ↑ Block 2. First widget call. MUST come before any chart.

3. show_widget call — Bar: connections vs max_connections (severity palette, near-red)
4. show_widget call — Bar: connections by application_name
   ↑ Block 3. Up to 4 charts. Never before the Key points widget.

5. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

6. ### Verdict
   The instance is at its connection ceiling for ordinary clients: 297 of 300 slots are in use and
   the remaining 3 are the default superuser reserve (the reserved count is not collected — it is
   stated as the default and confirmed with the operator), so new application connections are being
   refused; ~142 backends are idle-in-transaction, most from billing-worker, the oldest open ~23 min
   (by transaction start, not by last statement). The immediate step is to release the
   idle-in-transaction backends and cap that application's pool.
   ↑ Block 4 begins. Verdict is the first block of the summary, under the widgets.

7. ### Evidence
   Connections: p95 297 vs max_connections 300 (297 client backends live — the live list has no
   background rows in the count). Locks: no blocking chains. Host: CPU 38%, no swap.
   WAL/disk: wal_fs 41% used, checkpoints timed. Queries: no long-running heavy query.

8. ### Ruled out
   Host resources, I/O, WAL/replication, lock contention, and runaway maintenance all nominal.

9. ### Recommended next step
   Drill into live sessions to confirm the idle-in-transaction holders by PID, then review the
   billing-worker connection pool and set idle_in_transaction_session_timeout on its connections
   (a statement timeout never fires on an idle session).

10. **What would you like to do next?**
    2–4 numbered options, led by the live-session drill-down.
    ↑ Block 5. Always last.
```

For PLAIN profile, replace step 5 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. The verdict is section 1. Blocks 1–3 and the closing menu are unchanged.

## Full response stack — charts off

```
1. ## Diagnostic — pg-crm-3330@:9342, as of 14:37 local

2. ### Key points
   | Metric              | Value                                  |
   |---------------------|----------------------------------------|
   | Verdict             | Connection saturation — 297 / 300 (3 reserved by default) |
   | Idle-in-transaction | 142 backends — oldest 23 min           |
   | Top app             | billing-worker — 198 connections       |
   | Host / WAL / I/O    | all nominal                            |
   ↑ Two-column Markdown table. First ### block under the ## header.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### Verdict
   1–3 sentences (as above).

5. ### Evidence
   The subsystem lines; where a chart would have sat, embed an inline `### Key observations`
   fallback table INSIDE the relevant subsystem (e.g. connections-by-app), not above the verdict.

6. ### Ruled out
   One line.

7. ### Recommended next step + **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*). Then `### Verdict`, then `### Evidence` / `### Ruled out` / `### Recommended next step`. Never a body section before `### Key points`.
