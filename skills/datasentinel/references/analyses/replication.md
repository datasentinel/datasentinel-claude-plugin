# Replication analysis

Health check of **streaming replication** for one instance over a window — is any standby lagging, how big is the unreplayed WAL backlog, is replay paused, and is the lag sustained or bursty. *"Is the standby lagging?"*, *"how far behind is the replica?"*, *"is replication healthy?"*, *"why is the replica serving stale data?"*, *"is replay paused?"*.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

> 🛑 **Entry gate — TECHNICAL-only, with one exception.** Standby lag is infrastructure a PLAIN-profile user
> cannot act on: the remedies are network, standby-host, replay-configuration, slot and archiving
> work — the last two of which this analysis can only *point at* for an operator check, since no tool
> exposes slot or archiver state (see *How to read replication lag*). Full rule:
> `SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*.
>
> **If the active profile is PLAIN:**
> - **Lag, backlog, slots, failover readiness, replication health as a topic** → stop, don't run this
>   funnel. Ask what the application is experiencing and route on the answer (`workload.md`,
>   `io.md`, or `diag.md`, all of which still call `get_replication_metrics` or reach it through
>   triage).
> - **Stale reads — the exception** (*"the replica is serving old data"*, *"reads after a write come
>   back stale"*, *"users see yesterday's data on the reporting replica"*) → **run this analysis.**
>   That is an application symptom, not a metric request, and refusing it would regress the case this
>   file handles best. Run steps 1–3, then report the outcome as a **verdict** on ladder 2 of
>   `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not
>   measurement* — no lag seconds, no backlog bytes, no percentiles, no standby names. Lead the
>   recommendation with the developer-side action (**read from the main database for queries that
>   need current data**), escalation second. Skip steps 4–5's measurement detail and all charts.
>
> Never tell a PLAIN-profile user they lack access. Everything below the entry gate assumes TECHNICAL unless
> the stale-reads exception brought you here.

## When to use this

- The user asks about **replication, a standby/replica, lag, or failover readiness** — for a named instance or its standbys. **TECHNICAL only** (entry gate above).
- A `diag.md` triage flagged replication lag or a WAL-filesystem fill and the user wants to drill into the replication side. When you arrive this way you may already have a `get_replication_metrics` result — reuse it, don't re-fetch.
- Users report **stale reads** on a replica (application reads old data) — that's replay lag seen from the application. **Both profiles** — this is the entry gate's exception.

If the question is *"why is the WAL disk filling?"* with no replication angle stated, start with `diag.md` (replication is one of several suspects there). If the user asks about general slowness on the standby itself, that's `workload.md` / `system.md` on the standby — this file is about the *replication link*, not the standby's own workload.

## The tool

Built on **`get_replication_metrics`** — lag in both directions for the target instance:

- **`outgoing`** (this node as a **primary**, or as a cascading standby feeding others): one row per **WAL sender** — **write lag** and **replay lag** in seconds, plus the unreplayed WAL backlog in **bytes**. The rows are every entry of `pg_stat_replication`, unfiltered and keyed by `application_name`: a physical standby is one row, but so is a logical-replication subscriber's walsender — **with its own write and replay lag and backlog**, the subscriber's apply progress reported through its feedback, so a lagging subscriber reads exactly like a lagging standby — or a running `pg_basebackup` (0 backlog, `replay_lsn` is NULL), and a cascading standby lists its *own* downstream senders with a reduced set (`diff_wal_replayed` is 0 there). An `outgoing` row is therefore "a WAL sender", not necessarily "a standby" — the kind is read from `application_name` only; the numbers never identify it. Full field semantics: `references/tools.md` → *Fields that are not what their name suggests*.
- **`incoming`** (this node as a **standby**): replay backlog in bytes, replay delay in seconds, and the **replay-paused** flag — `pg_is_wal_replay_paused()`, i.e. the pause **requested**, which replay may not have reached yet.
- **`outgoing_percentiles`**: the per-sender lag distribution over the window — the mean plus the median and the thresholds for the slowest 25/10/5% of the window.

**An empty section means no streaming replication in that direction** — that's data, not an error, but on a standby `incoming` is never empty: the agent runs its replay query whenever the instance is in recovery, and a standby fed by `restore_command` alone (archive recovery, no walreceiver) reports a row of **0 backlog and 0 delay** — so a zero `incoming` row on a standby that appears in no primary's `outgoing` list may be archive-fed, and 0 there is not "caught up". It still takes `from_time`, `to_time`, `filters` with `pg_instance`, and `utc_time` like every analytics tool (no token argument), and follows the reading gate: read `context.sections`, then `context.analysis_guide`, then `metrics`.

Support tools (corroboration, not always needed): `get_instances` (the `type` field — primary or replica — tells you which direction to expect populated), `get_postgresql_metrics` (`wal_files`/`wal_size` are the **`pg_wal` footprint of the instance the call targets**, so run it on the *standby* for replay-lag backlog and on the *primary* only when something pins WAL there — see *How to read replication lag*; checkpoint behaviour), `get_system_metrics` (network throughput and disk pressure on the link), `get_workload` (was the primary's write load bursting when the lag spiked — and, on a primary, an `IPC:SyncRep` share is commits waiting for a synchronous standby: the one replication fault visible in sampled session load; its spelling and type are in `references/tools.md` → *Wait-event names — spelling by version*).

## How to read replication lag (read before interpreting)

- **Write lag vs replay lag are different faults.** High *write* lag = WAL isn't reaching the standby (network, an overloaded primary WAL sender, a standby host too slow to receive). Write lag fine but *replay* lag high = the standby receives WAL but doesn't apply it as fast (standby I/O/CPU pressure, replay conflicts with the standby's own queries, or replay deliberately paused or delayed).
- **A stopped standby is a *vanished* row, not a lagging one.** When a standby dies, its walsender ends after `wal_sender_timeout` (60 s by default) and the row leaves `pg_stat_replication`: because each `outgoing` row is the last sample in the window (`references/tools.md` → the `get_replication_metrics` row of *Per-tool reference*), a standby that vanished partway through keeps a **frozen** row for that window, indistinguishable from a live one; the signature is a row **absent** from a window that starts after the disconnect, or absent where the user expected it — never a row with climbing lag. Narrow the window to bracket when it went, say *"standby X is absent from the primary's view from HH:MM"* only for a window that shows it, and cross-check whether it is still a monitored instance (`get_instances`) before calling it down.
- **A flat, round-valued replay lag with low write lag is a delayed standby, not a lagging one.** `recovery_min_apply_delay` holds replay back by a fixed interval on purpose (a 30-minute or 1-hour value is typical): replay lag sits at that value all window, write lag stays near zero, and the backlog in bytes tracks the primary's write rate. The verdict ladder would call that *lagging*; it is **healthy and delayed by configuration**. The parameter is not collected by any tool — ask whether the standby is configured with an apply delay before reporting a steady round-number replay lag as a fault.
- **Mean vs the slowest tail separates sustained from bursty.** A low mean with a high slowest-5% threshold means short lag bursts (usually tracking primary write bursts — correlate with `get_workload`, and with `get_top_queries` by `wal_bytes` for who generated the burst, a lower bound since no tool returns an instance-wide windowed WAL rate); a high mean means the standby is *persistently* behind and the backlog is structural. **Read the folding first:** the lag columns of `pg_stat_replication` are NULL on an idle primary (no new WAL to time), and the platform stores a NULL lag as **0**. A window with idle stretches therefore pulls the mean *down* with zeros that mean "nothing to measure", not "caught up", and the median can sit at 0 while the busy half of the window lagged — compare the tail with the mean only after checking the window had write activity throughout (`get_workload` / WAL rate), and let the tool's `analysis_guide` say how the percentiles treat those zeros.
- **`replay_paused = true` is an operator state, not a performance problem — but the backlog still matters.** The flag is `pg_is_wal_replay_paused()`: a pause was **requested** — by `pg_wal_replay_pause()`, by a tool, or automatically when recovery reached its target with `recovery_target_action = pause`. Replay may still be finishing the record it was on (PostgreSQL 14+ distinguishes *pause requested* from *paused* with `pg_get_wal_replay_pause_state()`, which no tool runs), so say *"replay paused (or pause requested)"*. Report it as the headline; nothing about the lag figures is a performance finding until replay resumes. What does keep mattering is the **standby's disk**: WAL keeps arriving and accumulates in the standby's `pg_wal` for as long as the pause lasts — see the next bullet.
- **Backlog bytes are the risk number — and the risk sits on the node that holds the WAL.** Which node that is depends on *which* lag:
  - **Replay lag** (WAL received, not yet applied) means the WAL is already on the **standby**, in its `pg_wal`, where it stays until replayed. A growing replay backlog fills the **standby's** WAL filesystem — corroborate with `get_postgresql_metrics` run **on the standby instance** (`wal_files`/`wal_size`, its WAL-filesystem fill). The primary is not affected by replay lag by itself: a physical slot's `restart_lsn` advances on the standby's *flush* position, which replay lag does not hold back.
  - **Write lag** (WAL not yet received) means the WAL still sits on the **primary**, and whether it is *retained* there depends on what pins it: a replication slot the standby holds, `wal_keep_size` (`wal_keep_segments` before PG 13), or an `archive_command` that is failing. Without one of those, checkpoints recycle it and the standby will need the archive or a rebuild. **None of those parameters is collected** by any tool (`references/tools.md` → *Fields that are not what their name suggests*, collected parameters), so ask whether the standby uses a slot and whether `max_slot_wal_keep_size` caps it before saying the primary's disk is at risk — and name `pg_replication_slots.wal_status` as the operator check that settles it.
  - Lag *seconds* say how stale the replica is; backlog *bytes* say how close **that node** is to trouble. `diag.md` owns the disk-full differential once a filesystem is actually filling.
- **Replay conflicts can make replay lag unbounded.** When the standby's own queries conflict with replay (a long SELECT holding a page that an incoming VACUUM record cleans), `max_standby_streaming_delay` decides who waits: the default 30 s cancels the query, `-1` lets *one* standby query hold replay back indefinitely — and `hot_standby_feedback = on` avoids most of those conflicts at the price of bloat on the primary (the standby's oldest transaction pins the primary's cleanup horizon). Neither parameter is collected; when replay lag grows while the standby's host is idle and write lag is fine, ask for both, and point at `pg_stat_database_conflicts` on the standby as the operator check.
- **Percentile formatting.** The tool returns percentile fields — never surface the raw codes; use the human-readable forms per `references/communication-style-core.md` (e.g. *"the slowest 5% of the window"*, *"typical (median) lag"*).
- **Slot and archiver status are not exposed** by any tool, and a primary only lists the standbys *directly* connected to it (a cascading standby's downstream is invisible from here). When the evidence points at an inactive replication slot or a failing `archive_command` (the primary's `pg_wal` growing with no sender consuming it, or a vanished standby that used to hold a slot), say so and flag it for an operator check — don't guess beyond the data.
- **The per-tool `analysis_guide` wins** over the heuristics above when they conflict — `SKILL.md` → *Interpreting analytics responses*.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known. Note its `type` (primary or replica) from `get_instances`: it tells you whether to expect `outgoing`, `incoming`, or (cascading standby) both.

2. **Clarify the time window.** The standard rule — `SKILL.md` → *Step 3 — Choose an instance*, *Time window check* — applies unchanged. Present-tense phrasing (*"is the replica lagging?"*) uses a short trailing window computed from now — the same exception `real-time.md` documents. **No tool call until the window is confirmed** — given now, or inherited from this session's last confirmed window when the request continues that analysis, which counts as confirmed and is not re-asked (`SKILL.md` → *Time window check*).

3. **Gate — fire `get_replication_metrics` first, on its own.**
   - **Both directions empty** → no *streaming* replication in the window. Cross-check the `type` field: a supposed primary with no senders, or a supposed replica receiving nothing, is itself a finding — streaming stopped, never configured, or (on a replica) a standby with no walreceiver — note that an archive-fed standby shows an `incoming` row of zeros rather than an empty section, so "both empty" on a replica means the replay query itself returned nothing — report it with those readings and offer `diag.md` or an operator check. Stop; don't run the corroboration batch.
   - **Data present** → read the verdict from the gate: which senders (and what kind — a physical standby, a logical subscriber, a base backup), write vs replay lag, sustained vs bursty (mean vs tail, after the NULL-as-0 check), backlog size and trend **on the node that holds it**, replay-paused flag, and whether a sender *disappears* partway through the window.

4. **Corroborate only when the gate raises a question** — one parallel batch (cap 5), same window:
   - Lag tracks write bursts? → `get_workload` (was the primary busy; an `IPC:SyncRep` share is the synchronous-commit wait) + `get_top_queries` by `wal_bytes` (which statements generated the WAL that lagged — a lower bound on the rate, since no tool returns an instance-wide windowed WAL rate).
   - Replay backlog large or growing? → `get_postgresql_metrics` **on the standby instance** (its `pg_wal` footprint — `wal_files`/`wal_size` — and WAL-filesystem fill), because received-but-unreplayed WAL lives there. Ask before switching target instances.
   - Write backlog large, or a sender vanished? → `get_postgresql_metrics` **on the primary** (is its `pg_wal` growing — the sign that a slot, `wal_keep_size` or a failing archiver is pinning WAL), plus the question to the user about slots and `max_slot_wal_keep_size`, since those settings are not collected.
   - Replay lag with healthy write lag? → `get_system_metrics` **on the standby instance** if it's also monitored (its own host pressure) — ask before switching target instances; and ask about `recovery_min_apply_delay` and `max_standby_streaming_delay` when the host is idle.
   A clean gate (healthy lag, small backlog, no pause) needs no corroboration — report and stop.

5. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**. Omit sections with nothing meaningful (e.g. omit *Incoming replay* on a pure primary).

   ```markdown
   ## Replication analysis — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory
   rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Replication verdict
   Healthy / delayed by configuration / lagging / stalled / paused, in one or two sentences. Name the
   worst standby and the dominant direction (write vs replay); name a sender that vanished.

   ### Standby lag (outgoing)
   Per-sender table: write lag, replay lag, unreplayed WAL backlog. One row per `outgoing` row —
   a logical subscriber or a base backup is labelled as such, not read as a lagging standby.

   ### Incoming replay  *(standby instances only)*
   Replay backlog, replay delay, replay-paused flag.

   ### Lag distribution
   Typical (median) vs the slowest 5% of the window per standby — sustained vs bursty, and what
   the bursts correlate with if corroborated.

   ### WAL pressure & risk
   Backlog bytes vs the WAL-filesystem headroom **of the node holding the WAL** (standby for replay
   lag, primary for write lag or a pinned slot); WAL generation rate; how long until trouble if the
   trend holds. Flag slot/archiver for operator check when the data points there, and say which
   settings were asked for rather than read.
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile.** You are only here via the stale-reads exception in the entry gate. Don't render this section's measurements at all — no lag figures, no backlog sizes, no percentiles, no standby names. Report one verdict from **ladder 2** in `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement*, in the numbered findings-section shape that file mandates for chat — gain block included. The whole analysis reduces to: did the copy database fall far enough behind to explain what their users saw, and what should they do about it.

6. **Offer next steps** — 2–4 options tied to what the data showed:
   - Correlate a lag burst with primary activity (`workload.md` on the burst window).
   - Check the standby host's own resources (`system.md` on the standby) when replay is the laggard.
   - If a WAL filesystem is at risk → the `diag.md` disk-full differential, on the node that holds the backlog.
   - Re-check now with a short trailing window to see if the lag is recovering.
   Both standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*).

## Charts

Charts sit in block 3 of the Response stack (after the Key points widget, before the textual summary — see `SKILL.md`). **Don't emit a chart `show_widget` call before the Key points widget.** Convey — pick the most relevant chart type for each:

- Per-standby lag magnitudes (write vs replay side by side).
- Lag distribution per standby — typical (median) vs the slowest 10% / 5% of the window.
- Unreplayed WAL backlog per standby (bytes) — the risk chart, titled for the node that holds it (the standby's `pg_wal` for replay lag).
- When corroborated: primary write load or WAL generation over the window, to line bursts up against lag.

Severity palette (green normal · amber elevated · red alarming) — lag magnitude is a single-metric chart, not a wait-class breakdown. Cap at 4 charts.

## Full response stack — worked example (TECHNICAL, charts on)

```
1. ## Replication analysis — pg-crm-3330@:9342, 14:00–16:00 local

2. show_widget call — Key points metric cards (single call, 4 cards):
     "Worst standby — standby-par2 — replay lag 8m 40s peak"
     "Direction — write lag < 1s — replay is the bottleneck"
     "Backlog — 6.2 GB received, not yet replayed — growing on the standby"
     "Replay paused — no — replay running, just slow"
   ↑ Block 2. First widget call. MUST precede any chart.

3. show_widget — Bar: write vs replay lag per standby
4. show_widget — Bar: lag distribution (typical vs slowest 5%) per standby
5. show_widget — Bar: unreplayed WAL backlog per standby
   ↑ Block 3. Up to 4 charts.

6. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

7. ### Replication verdict
   standby-par2 is persistently behind on replay — WAL arrives promptly (write lag
   sub-second) but replay can't keep up; backlog grew all window. Not a configured
   delay: the lag climbs rather than holding a round value.

8. ### Standby lag (outgoing)
   Table (Standby, Write lag, Replay lag, Backlog). Two rows: standby-par2, and
   the logical subscriber crm_reporting (named from its application_name; its own
   12 MB backlog and 4 s replay lag are the subscriber's apply progress, reported as
   such, not read as a standby falling behind).

9. ### Lag distribution
   Median replay lag 3m; the slowest 5% of the window exceeded 8m — sustained, not
   bursty. The primary wrote continuously all window, so no idle-stretch zeros
   dilute the mean.

10. ### WAL pressure & risk
    The 6.2 GB sits in standby-par2's own pg_wal (received, not replayed); the
    primary is unaffected — its WAL filesystem at 61% reflects its own
    checkpointing, and replay lag does not pin WAL there. The standby's WAL
    filesystem was not measured in this call: checking it, and the standby host's
    pressure, is the next step. Whether a slot or wal_keep_size would retain WAL
    on the primary if the standby stopped was asked, not read.

11. **What would you like to do next?**
```

The stack above is the **TECHNICAL** rendering — the only profile that reaches this analysis as a topic.

## Full response stack — PLAIN (stale-reads entry only, charts on *or* off)

One stack covers both chart settings, because a PLAIN-profile user gets no charts from `get_replication_metrics` either way (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*). Nothing changes between the two environments here.

```
1. ## Are the reports showing old data? — pg-crm-3330, 14:00–16:00 local

2. ### Key points
   | Metric        | Value                                                        |
   |---------------|--------------------------------------------------------------|
   | Copy database | well behind — reads from it returned stale data              |
   | Main database | up to date throughout                                        |
   ↑ Verdicts as values. No lag figures, no backlog sizes, no standby names.

3. ### 1 — Reports reading stale data
   The copy database was well behind the main one for most of the window.

   | Why it matters | What to do |
   |---|---|
   | Your reports read from the copy, so they showed data as it stood some time earlier — the rows were written successfully, they just hadn't arrived yet. | Point the reports that must show current data at the main database instead, and keep the copy for reporting that tolerates a delay. |

   > ### Expected gain
   > Removes the staleness for those reports **immediately**, without waiting on any infrastructure change.

   ---

   ### 2 — The copy is not catching up
   The copy database has not been keeping up since the window began.

   | Why it matters | What to do |
   |---|---|
   | Until that is fixed, anything reading from the copy can show old data at any time. | Raise with whoever operates the database server: the copy has been falling behind steadily, not in brief spikes. |

   > ### Expected gain
   > Restores the copy as a **safe source for reads**, and removes the risk of this recurring.

   ---
   ↑ Developer-side action first, escalation second — see Recommendations in `communication-style-core.md`.
     No `### What we found` wrapper — the numbered sections are the findings block.

4. **What would you like to do next?**
```

❌ Forbidden in this stack: *"replay lag peaked at 8m 40s"*, *"6.2 GB of unreplayed WAL"*, *"standby-par2"*, *"the slowest 5% of the window"*, a lag-over-time chart, and *"you don't have access to replication metrics"*. Every one of those is a measurement or a refusal where a verdict belongs.

## Full response stack — charts off

```
1. ## Replication analysis — pg-crm-3330@:9342, 14:00–16:00 local

2. ### Key points
   | Metric        | Value                                              |
   |---------------|----------------------------------------------------|
   | Worst standby | standby-par2 — replay lag 8m 40s peak                     |
   | Direction     | write lag < 1s — replay is the bottleneck                 |
   | Backlog       | 6.2 GB received, not yet replayed — growing on the standby |
   | Replay paused | no — replay running, just slow                            |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### Replication verdict
   One or two sentences.

5. Scaffold sections (### Standby lag, ### Lag distribution, ### WAL pressure & risk).
   Where a chart would have sat, embed an inline `### Key observations` fallback
   table inside the relevant section (see *Chart fallback* in `references/visualization.md`).

6. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*).
