# WAL and checkpoint analysis

> 🛑 **TECHNICAL only** — see *Infrastructure metrics — PLAIN-profile restriction* in `SKILL.md`. This analysis is not offered to, and not run for, a PLAIN profile. Its entry gate and redirect are in *When to use this* below.

Drill-down to determine whether an instance is **WAL-bound** — spending its time waiting to write or flush the write-ahead log — and to pinpoint *which statements generate the WAL*, *whether the volume is logical work or full-page-image amplification*, and *which lever actually reduces it*. *"Why is WAL so large?"*, *"the disk is filling with WAL segments"*, *"commits are slow"*, *"how often are we checkpointing?"*, *"drill into the WAL wait I saw in the workload analysis."*

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## Contents

- When to use this
  - Entry gate — profile
- Two modes, one file
- The funnel (the spine of this analysis)
- How to read WAL (read before interpreting)
  - The discriminator — WAL bytes per row changed
  - Reading the wait split
  - Configuration parameters that matter here
  - Retention versus generation
  - The per-tool `analysis_guide` wins
- Procedure
- Recommendation guardrails
- Charts
- Full response stack — worked example (TECHNICAL, charts on)
- Full response stack — charts off

## When to use this

- The user asks about **WAL volume, WAL directory growth, checkpoint frequency, or slow commits**.
- A `workload.md` analysis classified the window as **WAL/commit pressure** (`LWLock:WALWrite` / `IO:WalSync` / `LWLock:WALInsert` dominant — the IO-class names are spelled `WALSync` / `WALWrite` on PostgreSQL ≤ 16, see *Reading the wait split*) and the user wants to drill in. This is the most common entry point — when you arrive this way you already have the `get_workload` result; reuse it and skip the gate in step 3.
- The user reports that the transaction-commit path is the bottleneck, or that `pg_wal` is consuming unexpected space.

Three neighbours to route away to:

- **Disk filling with an unknown cause** → `diag.md` first. It probes WAL among several suspects (replication slots, archiving failure, orphaned segments) and hands off here once WAL is localised. Arriving here directly assumes the answer.
- **Slow commits that turn out to be storage-bound** → hand off to `io.md` once the corroboration step shows the host write path saturated. This file owns *how much WAL and why*; `io.md` owns *whether the storage can absorb it*.
- **A standby retaining segments** → `replication.md`. This file detects the symptom (WAL directory large relative to the WAL generation rate) and hands off; it does not analyse the replication link.

### Entry gate — profile

**Check the active profile before anything else in this file, including the instance and window steps.**

- **TECHNICAL** → proceed to *The funnel*.
- **PLAIN** → **stop. Do not run this analysis, do not offer it, and do not name its tools.** The subject here is instance-level WAL volume, checkpoint behaviour, and the WAL parameter set — none of which a developer can act on, and all of which fall under the reporting restriction. Redirect to the symptom question — *"what is the application actually experiencing: are commits or writes timing out, is the whole database slow, or is something failing?"* — and route on the answer:

  | Answer | Route |
  |---|---|
  | Writes or commits are slow / timing out | `workload.md` — it will surface the same top statements, reported as application impact |
  | Everything is slow, cause unknown | `diag.md` |
  | Disk is filling up | `diag.md` — it probes WAL among several suspects and reports the outcome as a verdict |
  | A specific statement is slow | `query.md` |

  Never answer a PLAIN-profile user with *"you don't have access to that"*. They do have access to the answer — it arrives as a verdict from whichever analysis the redirect lands on, because those analyses still call the infrastructure tools. What is withheld is the WAL measurements and the GUC names, not the diagnosis.

  **`workload.md` is the main redirect target**, and it reaches most of what a developer needs from this file — but **not** from its mandatory batch alone. `get_top_queries` is in that batch at its default `total_time` ranking, and `references/tools.md` is explicit that *"ranked by `total_time`, a statement generating most of an instance's WAL routinely sits near the bottom of the list"*. So *"the statement is in the result you already have"* is not something this redirect can promise.

  What it can promise: **`workload.md` may re-rank by `wal_bytes` for a PLAIN-profile user.** `get_top_queries` is not one of the four restricted tools, and Gate 2 states that tool batches are identical for both profiles — the restriction governs what is *reported*, never what is *called*. So on WAL/commit pressure the workload path fires `get_top_queries` with `by = "wal_bytes"`, identifies the statement, and reports it as **application impact with no WAL figures**: the statement and its share of the problem, not `wal_bytes`, not the per-row amplification figure, not the checkpoint story. See `references/analyses/workload.md` → step 6, the WAL row.

  ❌ **Don't withhold the call to protect the output.** Dropping the `wal_bytes` rerank is the over-blocking failure `SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction* → *What stays open* warns about: it doesn't simplify the answer, it deletes the developer's statement-level diagnosis and leaves them with a verdict about a statement nobody identified.

## Two modes, one file

The requests in *When to use this* are two genuinely different questions, and **the mode decides
whether step 3's wait-share gate applies.** Determine the mode from the request before anything else.

| Mode | The question | Cue | Step 3 gate |
|---|---|---|---|
| **WAL-bound** — wait-driven | *Is the commit path what's slowing this instance down?* | *"commits are slow"*, the transaction-commit path is the bottleneck, the WAL events of *Reading the wait split* dominant (either spelling), *"drill into the WAL wait I saw in the workload analysis"*, arriving from `workload.md`'s **WAL/commit pressure** classification | **Applies.** The ~15% floor decides whether the funnel is worth running |
| **Volume** — capacity-driven | *Why is there this much WAL, and what is producing it?* | *"why is WAL so large?"*, *"the disk is filling with WAL segments"*, `pg_wal` consuming unexpected space, *"how often are we checkpointing?"*, WAL generation rate | **Does not apply.** Go straight to the attribution batch |

> 🛑 **Never gate a volume question on wait share.** WAL volume, retention, and checkpoint frequency
> are **not** wait phenomena, and the ~15% floor does not measure them. A `pg_wal` directory filling
> because of a stuck replication slot or a failing archiver produces **zero** WAL waits; an instance
> checkpointing every 40 seconds on an undersized `max_wal_size` can sit far below the floor while
> generating enormous volume. Stopping at step 3 in those cases answers a question the user didn't
> ask — *"the window isn't WAL-bound, here's the dominant wait instead"* — and withholds the
> `get_postgresql_metrics` checkpoint evidence, the `wal_bytes` ranking, and the retention comparison
> that **are** the requested diagnosis. It also strands *Retention versus generation* below, which
> can't run at all if step 3 has already terminated the analysis.
>
> The floor's own wording says it decides *"whether the funnel is worth running"*. In volume mode that
> question is already answered: the user has the symptom in front of them.

**Both modes converge.** After the attribution batch the two run identically — same computation, same
verdict structure, same corroboration branches. The mode changes the entry, not the analysis, and a
window can be both (slow commits *and* a growing directory) — in that case run it as volume mode,
because that's the mode without a stopping condition.

## The funnel (the spine of this analysis)

Three beats: **gate → attribute → corroborate.** Same shape as `io.md`, deliberately — **with one difference that decides whether the first beat gates anything at all** (see *Two modes* below).

1. **`get_workload`** — *gate*, in **WAL-bound mode** only. Is the instance actually waiting on WAL, and is it write contention, fsync, or insert contention? If the WAL share is minor, stop here. In **volume mode** this call still runs, but as context rather than as a gate — a low WAL wait share never stops a volume investigation.
2. **The attribution batch** — *attribute*. Three calls in parallel that together answer the one question this analysis exists for: **is the WAL volume logical work, or full-page images?**
   - `get_top_queries` with `by = "wal_bytes"` — which statements generate the WAL. **The spine.** No other call in the platform answers this.
   - `get_postgresql_metrics` — checkpoint frequency and bgwriter pressure over the window, plus the current parameter set and any parameters that changed during it.
   - `get_top_tables` with `by = "n_tup_upd"` — the full-page-image exposure surface: update volume against HOT ratio, `fill_factor`, and page count.
3. **Corroboration** — *conditional, one branch per condition*. Never fired wholesale; each has an entry condition (see step 6).

## How to read WAL (read before interpreting)

### The discriminator — WAL bytes per row changed

This is the single most important derived figure in the analysis, and it is not returned by any tool. Compute it per statement:

```
wal_bytes / rows        (from get_top_queries, for statements where rows ≈ row modifications)
```

The quotient is in bytes and is written scaled, like every figure you compute (`~1.5 KB of WAL per row`, never `1536.4 bytes`; `references/communication-style-core.md` → *Units and precision*).

It is a heuristic standing in for a measurement the platform does not have: `pg_stat_statements` also counts `wal_fpi` and `wal_records` per statement (PG 13+), which would settle the full-page-image question directly, but **no tool returns them** — `wal_bytes` is the only WAL column exposed (`references/tools.md` → *Fields that are not what their name suggests*). So the per-row figure, corroborated as described below, is the whole discriminator; never write as if an FPI count were in hand. `wal_bytes` itself is populated from **PostgreSQL 13**: on an older major every statement reports 0, the ranking is meaningless, and the honest line is *"not measured on this version"*, not *"no statement generates WAL"*.

**Scope — compute it for `INSERT` / `UPDATE` / `DELETE` statements only.** `rows` approximates row modifications for those and for nothing else, so the ratio misleads everywhere else: a `SELECT` returning a million rows with near-zero WAL yields a meaninglessly small figure, and a statement whose `rows` counts only its outer result (a cascading `DELETE`, a `MERGE`) yields a meaninglessly large one. Identify the statement type from the SQL text, leave the per-row cell blank for the rest, and never rank on a figure whose denominator doesn't mean what it says.

Then compare statements against each other on the same instance. The comparison is what carries the signal, not the absolute number:

| Per-row WAL | Reading |
|---|---|
| Tens to low hundreds of bytes | **Logical WAL** — the record describes the row change and little else. Normal |
| Kilobytes, on **wide or TOASTed rows** — any statement type, `INSERT` and `DELETE` included | **Logical WAL, honestly earned** — the row itself is kilobytes, so the record describing it is too. Nothing is amplified and there is no WAL lever: the volume is the data. Rule this out **before** reading either row below |
| Kilobytes, on **narrow rows**, from `UPDATE`s on a table with a high HOT ratio | **Full-page images — the leading hypothesis**, not a conclusion. If each update is the first touch of that page since the last checkpoint, the whole page is logged — up to `block_size` (8 KB by default; `get_instances` returns the instance's value) minus the page's free-space hole, so a kilobytes-per-row figure a little under the block size is the signature. Confirm it (next paragraph) before recommending anything; the lever, once confirmed, is checkpoint spacing and WAL compression, not the query |
| Kilobytes, on **narrow rows**, from `UPDATE`s on a table with a **low** HOT ratio | **Index maintenance amplification** — updates touch indexed columns or the page has no free space, so every update writes new index entries as well. The lever is `fillfactor` or the update path itself |

**Row width comes first, and it is the row this table gained by being wrong about.** A bulk load of
4 KB rows produces kilobytes of WAL per row with nothing amplified, and it will do so on a table whose
HOT ratio is high, low, or undefined — so reading the ratio before ruling out width classifies an
ordinary wide-row workload as a checkpoint problem and sends the user to `wal_compression` for a volume
that is simply the data they inserted. Estimate width from the statement text and the target relation's
`size / n_live_tup`; a per-row WAL figure in the same order of magnitude as the row is logical WAL.
**Those two fields come from the relation itself** — the `get_top_tables` result when it happens to be
there, otherwise a `get_table_details` call for it (step 4b). A relation missing from an update-ranked
survey is the normal case for an `INSERT`-driven finding, not an edge case, so treat the lookup as part
of the procedure rather than a fallback.

**The HOT ratio only speaks about `UPDATE`s.** `n_tup_hot_upd / n_tup_upd` (from `get_top_tables`)
describes whether *updates* avoided index maintenance — it says nothing about inserts or deletes, and
on an insert-heavy table `n_tup_upd` is near zero, making the ratio undefined rather than "low".
**Never route an `INSERT` or `DELETE` through the last two rows**: a near-zero ratio there is an
absence of updates, not evidence of index amplification. The *Scope* note above admits those statement
types into the per-row figure on purpose — the figure is meaningful for them, the HOT discriminator is
not.

**And HOT is not the same question as full-page images.** HOT describes index-maintenance avoidance
and same-page placement; an FPI is caused by the first touch of a page after a checkpoint. The two are
independent mechanisms, so a high HOT ratio *raises* the FPI hypothesis without establishing it.
Confirm with page-level or checkpoint-level evidence before recommending a lever:

- **`checkpoints_req` vs `checkpoints_timed`** and the checkpoint interval from `get_postgresql_metrics` — frequent checkpoints multiply first-touches, and are what make FPIs the plausible reading in the first place. Widely spaced checkpoints with high per-row WAL argue *against* FPIs. Read the counters the way *Configuration parameters that matter here* prescribes: `checkpoints_req` is **any** non-timed checkpoint, not only a volume-triggered one, so the interval, not the counter alone, says whether `max_wal_size` is the cause.
- **The table's page count against the pages it actually touches per checkpoint interval** — the first-touch test is *how many distinct pages are updated between two checkpoints*, not rows per page (rows per page is only row width, which the step above has already dealt with). A table whose updates concentrate on a few hot pages — a counters table, the most recent partition — re-touches pages already logged since the last checkpoint, so most updates are not first-touches; a large table taking random-access updates (`n_tup_upd` spread across far more distinct pages than fit between checkpoints) makes nearly every update a first-touch. Estimate it from the table's page count (`size / block_size`), its update count over the window, and the checkpoint interval; compare two update-heavy tables on the same instance and the difference is usually stark.
- **`full_page_writes`** — if it is off, routine FPIs are not the explanation, whatever the ratios say. Two residues survive it, and both are worth a glance before ruling FPIs out: full-page images are **always** written while a base backup is in progress (`pg_backup_start` forces them regardless of the setting), and `wal_log_hints = on` or data checksums add an FPI on the first hint-bit change of a page after a checkpoint — so a window overlapping a backup, or a checksummed instance with a read-mostly table, can show FPI volume with the parameter off.

Say *"consistent with full-page images"* until one of those corroborates, and *"full-page images"*
after. The last two rows take **opposite fixes**, so never recommend lowering `fillfactor` without
checking the HOT ratio first — see *Recommendation guardrails*.

Two update-heavy tables on the same instance are the easiest comparison to make: run the per-row figure
and the page-count check on both, and the amplified one usually stands out starkly.

### Reading the wait split

**Spelling first.** The IO-class names below are the PostgreSQL 17+ spelling; on PG ≤ 16 the same events are `IO:WALWrite`, `IO:WALSync`, `IO:WALInitSync`, and the platform stores whichever the instance reports. Match the lookup **case-insensitively**, sum both spellings, and write the instance's own spelling in anything the user sees. `LWLock:WALWrite` is a *different* event from `IO:WalWrite` on every version (the lock versus the write itself) and keeps its upper case. The rule and the full list are in `references/tools.md` → *Wait-event names — spelling by version*; this table only applies them.

| Dominant WAL wait in `get_workload` | What it means | Where the fix lives |
|---|---|---|
| `LWLock:WALWrite` | Backends queueing on the lock that serialises WAL writes | Volume reduction, or the write path can't keep up. Both branches from the attribution batch |
| `IO:WalWrite` (`WALWrite` on ≤ 16) | The WAL `write()` itself | Write throughput on the WAL mount; read with `IO:WalSync` below |
| `IO:WalSync` (`WALSync` on ≤ 16) | Waiting for a WAL segment to reach durable storage | Storage-side. Corroborate against the host write path before concluding anything |
| `LWLock:WALInsert` | Contention on the insert locks protecting WAL-buffer insertion | High commit concurrency, or very large individual records (bulk loads, wide rows). **Not** by itself a `wal_buffers` signal — the full-buffer symptom is the next row |
| `LWLock:WALBufMapping` | Backends waiting for a WAL buffer page to be freed by a write | `wal_buffers` too small for the write burst. The direct counter, `pg_stat_wal.wal_buffers_full` (PG 14+), is **not collected by any tool** — hand it to the operator as the confirming check rather than reading it |
| `IO:WalInitSync` (`WALInitSync` on ≤ 16) | Fsync of a **newly created** WAL segment | Segments are being created instead of recycled, so the recycle pool is too small for the generation rate — a **`min_wal_size`** sizing signal (raise it so more segments are kept for reuse), or `wal_init_zero` / `wal_recycle` on a copy-on-write filesystem. Not a `max_wal_size` signal |
| `IPC:SyncRep` | A commit waiting for a synchronous standby to confirm | **Replication**, not WAL generation: hand off to `replication.md`. `synchronous_standby_names` is not in the collected parameter set — ask which standbys are synchronous |

Read the **combined** share for the gate, but name the dominant individual event in the verdict — the fix differs per row.

### Configuration parameters that matter here

From `get_postgresql_metrics`, whose collected set is the `Write-Ahead Log%` category (plus the five others listed in `references/tools.md` → *The two parameter sections of `get_postgresql_metrics`*). Read the current values *and* the changed-during-window set; a parameter change inside the window is frequently the whole finding.

`max_wal_size` · `min_wal_size` · `checkpoint_timeout` · `checkpoint_completion_target` · `checkpoint_warning` · `full_page_writes` · `wal_compression` · `wal_buffers` · `wal_level` · `wal_log_hints` · `synchronous_commit` · `wal_writer_delay` · `archive_mode` · `wal_init_zero` / `wal_recycle`

**Not in the collected set, so asked for rather than read:** `wal_keep_size` and `max_slot_wal_keep_size` (`Replication` category; both PG 13+ — `wal_keep_segments` before, in segments not bytes), `max_wal_senders`, `max_replication_slots`, `synchronous_standby_names`. Never write *"`max_slot_wal_keep_size` is at its default of −1"* from this tool's output: the key is absent because it is not collected, not because it is unset.

This file reads the WAL family in the context of WAL pressure. The **whole-parameter-set** review — every family, read against the instance's version, role and host, plus what changed during the window — lives in `references/analyses/config.md`.

**The checkpoint counters, read correctly.** `checkpoints_req` counts every checkpoint that was *not* the timed one: the volume trigger (`max_wal_size` reached), but also a manual `CHECKPOINT`, the one at the start of a base backup, `CREATE DATABASE … STRATEGY = FILE_COPY`, and shutdown. So requested-over-timed is the headline **cue**, not the finding, and it becomes a `max_wal_size` finding only after the interval test: divide the window by the checkpoint count and compare the result with the interval the volume trigger would produce — the server requests a checkpoint when the WAL written since the last one approaches roughly `max_wal_size ÷ (1 + checkpoint_completion_target)` (`checkpoint_completion_target` is 0.9 by default from PostgreSQL 14 and 0.5 before, and it is in the collected set — read it rather than assuming; the `1 +` is PostgreSQL 11 and later, which keep WAL back to the last checkpoint only; 10 and before divide by `2 + checkpoint_completion_target`), so the expected interval is that quotient divided by the window's WAL generation rate. **No tool returns that rate for an arbitrary window**: the closest figure is the ranked statements' `wal_bytes` summed over the window length, which is a **lower bound** (the ranking is top-N, and the WAL no statement owns — autovacuum, hint bits, checkpoint full-page images, statements the platform never recorded — is outside it), so the expected interval it yields is an **upper bound**; `get_instances.wal_size` ÷ 6 h is instance-wide, but only for the six hours ending now. Read the test accordingly: an observed interval **at or below** the expected one is consistent with the volume trigger, one well above it is not. If the two agree within the precision of per-minute aggregates, checkpoints are volume-triggered, the parameter is undersized for the write rate, and every extra checkpoint multiplies full-page-image volume. If the observed interval is much longer than that quotient, the requested checkpoints have another source — name it rather than retuning. `checkpoint_warning` is the direct signal when the server log is available (it fires when checkpoints come closer together than its value), and is worth naming as the confirming check. On every version `checkpoints_timed` **also counts checkpoints skipped** for lack of WAL activity (the checkpointer increments it before deciding whether there is anything to write; PostgreSQL 18 added `num_done` to separate them, which the platform does not expose) — so on an idle instance `checkpoints_timed` climbs without a single checkpoint having run, and a high timed count alone is not evidence of checkpoint work. On PostgreSQL 17+ the platform keeps the same two keys but fills them from `pg_stat_checkpointer`, which counts checkpoints only — on a 17+ **standby** the restartpoints are separate columns the agent does not collect, so both counters stay near 0 there, whereas before 17 they included restartpoints — (`references/tools.md` → *Fields that are not what their name suggests*).

### Retention versus generation

A large WAL directory has two entirely different causes, and conflating them sends the analysis in the wrong direction:

- **Generation** — the instance produces WAL faster than checkpoints recycle it. Addressed by this file.
- **Retention** — segments are held for a replication slot, an archiver that is failing, or `wal_keep_size` (PG 13+; `wal_keep_segments` before). Addressed by `replication.md` or `diag.md`. Neither `wal_keep_size` nor `max_slot_wal_keep_size` is in the collected parameter set, so the retention branch asks for them; it never reports them as unset.

Compare the WAL directory size against the WAL generated during the window. The directory size is `wal_size` from **`get_postgresql_metrics`** (the `pg_ls_waldir()` footprint); the generated volume is the sum of `wal_bytes` across statements, or `wal_size` from `get_instances` — which is WAL **generated** over that tool's own ~6 h window and never the footprint (`references/tools.md` → *Fields that are not what their name suggests*). Confusing the two reports a filling disk as fine, or a quiet one as full. When the directory dwarfs what the window's generation rate would explain, suspect retention and hand off rather than tuning checkpoints. Two readings to carry into the handoff: a standby's **replay** lag does not retain WAL on the primary (the slot's `restart_lsn` follows the standby's *flush* position, and replay-lagged segments sit in the standby's own `pg_wal`), so a large primary directory points at a slot whose standby is not *receiving*, a failing archiver, or `wal_keep_size`; and a full `pg_wal` ends in a PANIC shutdown, not in corruption — committed data survives it.

### The per-tool `analysis_guide` wins

Each tool ships its own thresholds via the reading gate (see `SKILL.md`); follow them over the generic heuristics above when they conflict.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known.

2. **Clarify the time window.** The standard rule — `SKILL.md` → *Step 3 — Choose an instance*, *Time window check* — applies unchanged.

   **No tool call until the window is confirmed** — given now, or inherited from this session's last confirmed window when the request continues that analysis, which counts as confirmed and is not re-asked (`SKILL.md` → *Time window check*).

3. **Resolve the mode, then gate accordingly** (see *Two modes, one file* above).

   **WAL-bound mode — fire `get_workload` first, on its own.** Sum the shares of `LWLock:WALWrite`, `LWLock:WALInsert`, `LWLock:WALBufMapping`, and the IO events in **both spellings** — `IO:WalSync` / `IO:WALSync`, `IO:WalWrite` / `IO:WALWrite`, `IO:WalInitSync` / `IO:WALInitSync` — matching the names case-insensitively. A sum written in the PG 17 spelling alone **undercounts the gate on every PG ≤ 16 instance**, and the stop below then fires on a window that is WAL-bound. `IPC:SyncRep` is read alongside but **not** summed into the gate: it is a replication wait, and a window it dominates hands off to `replication.md` rather than running this funnel.

   - **Combined WAL share below ~15%** → stop. Tell the user the window isn't WAL-bound, name the shape that does dominate, and offer the matching path. Don't run the attribution batch just because it was asked for — in this mode the funnel only makes sense once WAL pressure is confirmed.
   - **Arriving from a workload analysis already in this session** that classified the window as WAL/commit pressure → reuse that `get_workload` result, don't re-fetch.

   The ~15% figure is an indicative floor for deciding *whether the funnel is worth running*, not a platform threshold. If `get_workload`'s `analysis_guide` states one for WAL waits, it wins — see *The per-tool `analysis_guide` wins* above.

   **Volume mode — no gate. Fold `get_workload` into the attribution batch** and go straight to step 4 with four parallel calls instead of three. It's still worth having: it tells you whether the volume is *also* hurting the commit path, which changes the emphasis of the verdict but never whether the analysis proceeds. **A low WAL wait share here is a finding, not a stop** — *"the volume is high but nothing is queueing on it yet"* is a useful thing to be able to say, and it is the answer to a question the user didn't ask only if you stop there.

   ❌ **Forbidden in volume mode:** replying *"the window isn't WAL-bound — the dominant wait was X"* to *"why is `pg_wal` filling the disk?"*. The user reported a capacity symptom; the dominant wait is not an answer to it, and the analysis that answers it starts at step 4.

4. **Fire the attribution batch in parallel** — three calls (WAL-bound mode) or four (volume mode, `get_workload` included), same window:

   `get_top_queries` (`by = "wal_bytes"`) · `get_postgresql_metrics` · `get_top_tables` (`by = "n_tup_upd"`) · *(volume mode)* `get_workload`

   **Volume mode — check retention before tuning anything.** `get_postgresql_metrics` carries the checkpoint counters, the `pg_wal` footprint (`wal_size`) and the parameter set, so the *"generation or retention?"* question in *Retention versus generation* above is answerable from this batch — the retention *parameters* themselves are not in it and are asked for. Settle it **before** drafting a `max_wal_size` or `checkpoint_timeout` recommendation: a directory held open by a replication slot or a failing archiver doesn't shrink when you retune checkpoints, and `replication.md` / `diag.md` own that branch.

   **Widen only the `get_top_tables` window to cover the `xx:59:59` hourly mark** — its table/index metrics are collected once per hour and stamped at `xx:59:59`, so a narrow gate window can return no rows even when the others have data. Keep the other two on the gate window. See the *Time-window rule for `get_top_tables` and `get_table_details`* in `references/tools.md` — the same widening applies to the step 4b `get_table_details` calls.

   **Profile note.** This batch only ever runs for a TECHNICAL-profile user — the entry gate in *When to use this* stops a PLAIN-profile user before step 1. That gate restricts **this analysis as a topic**; it does not restrict the tools. `get_postgresql_metrics` remains callable in any other analysis for either profile (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*, Gate 2), so never drop it from `workload.md`, `io.md`, `tables.md`, or `diag.md` on profile grounds — that is exactly how a redirected developer still receives a verdict.

   Read each response's `context` (sections, then `analysis_guide`) before its `metrics` — the reading gate applies per call.

4b. **Resolve the WAL-leading relations — required before any classification.** The batch's table call is ranked by `n_tup_upd` with a default `limit` of 50, so it is an **update survey, not a lookup**: a statement whose target sees few updates — every `INSERT`, every `DELETE`, and any table outside the top 50 by update volume — will be **absent from that result**, and with it the `size` and `n_live_tup` that row width is estimated from. Left there, step 5's mandatory row-width check has nothing to run on and the analysis falls through to the HOT branches, which is exactly the misclassification the discriminator was written to prevent.

   So, once `get_top_queries` returns: read the target relation out of each leading WAL statement's SQL text, and for **any** of them not present in the `get_top_tables` result, call `get_table_details` (`database`, `relname`, and `schemaname` resolved per *Single-table tools* in `references/tools.md`) for that relation. A target none of that order resolves gets the one schema question of *Single-table tools*, in its TECHNICAL wording (this analysis runs for a TECHNICAL-profile user only), before the batch; the volume-only answer below is for a target still unresolved after it. Batch these together — one call per missing relation, within the parallel cap of 5, and only for the statements you are actually going to classify (the top few by `wal_bytes`, not all twenty).

   ❌ **Never classify a statement whose target relation you could not resolve.** Say the target wasn't retrievable and stop at the volume finding — *"this statement generated 63 GB; I could not size its rows, so I can't tell you whether that's amplification"* is a legitimate answer. Guessing the width, or skipping to the HOT ratio because the table is missing, is not.

5. **Compute the per-row WAL figure** for the top WAL-generating statements, **rule out row width first** (from the relation resolved in 4b), and then — for `UPDATE`s only — cross-reference each against its target table's HOT ratio and page count in the `get_top_tables` result. This is the analytical core; do it before drafting anything. State the resulting classification (logical / **wide-row logical** / full-page-image / index-maintenance) in the *WAL verdict* section, and say *"consistent with full-page images"* rather than *"full-page images"* until checkpoint or page-count evidence corroborates it — see *The discriminator* above.

6. **Corroborate — conditionally.** Fire only the branches whose condition is met. Each is one call; batch them if several apply, within the parallel cap of 5.

   | Condition from steps 3–5 | Call | Question it settles |
   |---|---|---|
   | `IO:WalSync` (either spelling) share exceeds `LWLock:WALWrite`, or fsync waits are non-trivial | `get_system_metrics` | Is the storage the limit rather than the lock? Write latency and throughput (all block devices combined — the tool has no per-device latency), plus filesystem usage. Host CPU and memory being comfortable says nothing about fsync latency, so this branch can confirm storage pressure but never clear it on CPU grounds |
   | WAL directory size (`wal_size` of `get_postgresql_metrics`) is large relative to the window's generation rate | `get_replication_metrics` | Is a standby or slot retaining segments? If yes, hand off to `replication.md` — the fix is not here. A standby that is **receiving** but slow to replay does not retain WAL on the primary; look for one that stopped receiving, or a vanished `outgoing` row |
   | `IPC:SyncRep` carries a visible share | `get_replication_metrics` | Commits are waiting on a synchronous standby: the commit latency is the replication link's, and `replication.md` owns it |
   | One statement carries the bulk of the WAL | `get_query_details` | Its captured plan, its wait split, and whether the write path is what the SQL suggests |
   | WAL or checkpoint metrics show gaps, flatlines, or zero runs | `get_annotations` | A collection failure rather than a genuine drop |

   **There is no `get_postgresql_stat_io` branch in this funnel, at any version.** `pg_stat_io` gained its WAL rows (`object = wal`) in **PostgreSQL 18**, two releases after the view itself — and the same release dropped the `wal_write` / `wal_sync` counters and their timings from `pg_stat_wal`. Nothing here depends on either: the WAL write and fsync pressure is read from the wait events, and the checkpoint counters come from `get_postgresql_metrics`, which is in the attribution batch on every run. Don't add such a branch: below 18 the WAL rows are absent and an ungated call invites a fabricated reading, and the tool's own section text misstates the version as 16 (`references/tools.md` → *Fields that are not what their name suggests*, the `object = wal` row).

7. **If the attribution batch comes back empty** — WAL pressure or volume established, but no statements ranked by `wal_bytes` — first check the version: below PostgreSQL 13 `wal_bytes` is 0 everywhere and the empty ranking is "not measured", not "nothing tracked". On 13+ the WAL is being generated outside tracked statements. Be precise about what "tracked" means: `pg_stat_statements` records a manual `VACUUM`, `CREATE INDEX` or `REINDEX` as a statement when `track_utility` is on (its default), so those *do* appear in the ranking under the session that ran them; what never appears is **autovacuum** (its workers run no statement), **hint-bit and freeze writes** on pages that `SELECT`s dirtied, **checkpoint-driven full-page images** that no statement owns, and — on a **subscriber** — logical replication, whose apply worker writes the WAL as a background process. On the publisher, by contrast, logical replication *reads* WAL and generates none. Also recall the platform's own filter (`references/tools.md`, the `get_top_queries` row): a statement under 2 calls and 1 s in a cycle, or arriving after the daily statement limit, is not recorded even though `pg_stat_statements` has it. Say which of these applies and lean on `get_postgresql_metrics` (checkpoint and bgwriter counters) to characterise it; offer `maintenance.md` as the follow-up.

8. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**, prose on the next line. Omit any section with nothing meaningful, except where marked always-present.

   ```markdown
   ## WAL analysis — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### WAL verdict
   **Always present.** Is the window WAL-bound, which WAL wait dominates, and — the part that decides every recommendation below — is the volume logical, full-page-image, or index-maintenance amplification. The one-line answer.

   ### Where the WAL comes from (statements)
   Top statements by WAL generated, with the per-row WAL figure alongside. SQL snippet per the identifier-suppression rule. The comparison between statements is the point; a single-row table wastes the section.

   ### Full-page-image exposure (tables)
   For the tables behind those statements: update volume, HOT ratio, `fill_factor`, page count, size. This is what makes the verdict's classification defensible rather than asserted. These figures are hourly aggregates, so over a multi-hour window a table whose access pattern shifts mid-window is averaged out — read the HOT ratio as the window's average, and say so when the window spans several hours.

   ### Checkpoint and configuration
   Checkpoint frequency, requested versus timed **with the interval test** (requested checkpoints are attributed to `max_wal_size` only when the observed interval is at or below `max_wal_size ÷ (1 + checkpoint_completion_target)` ÷ WAL rate, the rate being the ranked statements' lower bound), and the WAL parameter set — including any parameter that changed during the window. From `get_postgresql_metrics`. Say that the timed count includes skipped checkpoints on every version.

   ### WAL retention  *(only when the retention branch fired)*
   WAL directory size (`wal_size` of `get_postgresql_metrics`) against the window's generation rate; slot or standby retention if found — a standby that stopped receiving, never one that is merely slow to replay. Usually ends in a handoff rather than a recommendation.

   ### Host write path  *(only when the storage branch fired)*
   Write latency and throughput on the WAL mount. The line that decides "reduce the volume" versus "the storage cannot absorb it".
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout, and for this analysis it is the only one — the entry gate at the top of this file means a PLAIN-profile user never reaches it. The TECHNICAL half of `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* applies; its PLAIN half does not.

   **There is no PLAIN rendering of this scaffold, by design.** Unlike `io.md` and `tables.md` — which stay fully open and merely convert their infrastructure sections into verdicts — this analysis has no developer-facing form: strip the WAL measurements, the checkpoint counters, and the GUC names and nothing actionable remains. The gate in *When to use this* is therefore the whole answer, and it fires before step 1 rather than shaping the output here. Same treatment as `system.md` and `replication.md`.

   If you find yourself drafting numbered findings sections from this template, the entry gate was missed — go back and run the redirect instead.

9. **Offer next steps** — 2–4 concrete options tied to what the funnel showed, most impactful first, plus both standing report options. Candidates:
   - Drill into the top WAL-generating statement's plan and write path (`get_query_details`).
   - If retention was implicated → hand off to the replication analysis.
   - If the host write path was saturated → hand off to `io.md` for the storage story.
   - If a table's HOT ratio is low → hand off to `tables.md` for the object-health picture.
   - Compare against a quieter window (`compare.md`) to establish whether the WAL rate is a regression or the norm.
   - Both standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*).

## Recommendation guardrails

These are specific to WAL and override the generic recommendation rules where they conflict. Every action still carries its mechanism and its expected gain per `references/communication-style-core.md` → *Recommendations — rationale, expected gain, impact order*.

| Never | Why |
|---|---|
| Recommend disabling `full_page_writes` | It is the protection against torn pages on crash. The WAL reduction is real and the data-loss exposure is unacceptable. Not a tuning knob |
| Recommend `synchronous_commit = off` without stating the durability cost in the same cell | It trades committed transactions for throughput. A gain claim with that cost hidden is worse than no recommendation |
| Recommend lowering `fillfactor` when the HOT ratio is already near 100% | The table is already achieving in-page updates; lowering it wastes space and fixes nothing. Check the ratio first — this is the most likely misfire in the whole analysis |
| Recommend raising `fillfactor` on an update-heavy table | The default is already 100 — the maximum — so there is nothing to raise to, and on a table below 100 the headroom was left there to keep HOT updates in-page; removing it is the opposite of the intended effect |
| Recommend `max_wal_size` changes without naming the recovery-time and disk-footprint cost | Longer checkpoint intervals mean more WAL to replay on crash and a larger `pg_wal` |
| Recommend `max_wal_size` from `checkpoints_req` alone | Requested checkpoints have several sources (manual `CHECKPOINT`, base backups, shutdown). Run the interval test in *Configuration parameters that matter here* first; a `max_wal_size` raise against checkpoints that a backup schedule requested changes nothing |
| Attribute `IO:WalInitSync` to `max_wal_size` | That event is a freshly *created* segment being fsynced — the recycle pool ran dry. The lever is `min_wal_size` (or `wal_init_zero` / `wal_recycle` on a copy-on-write filesystem) |
| Fabricate a checkpoint interval when `get_postgresql_metrics` wasn't in the batch | Bound the gain or name the confirming measurement instead — never invent the number |
| Recommend `wal_compression` or checkpoint retuning on a **wide-row** workload | The volume is the row data, not amplification — there is nothing for either lever to compress or space out. Rule out row width before either one; see *The discriminator* |
| Recommend either full-page-image lever while the classification is still *"consistent with full-page images"* | The hypothesis isn't corroborated, so the gain is unquantifiable and the lever may target nothing. Name the confirming measurement (checkpoint counters, page count, `full_page_writes`) as the next step instead |

Two levers worth naming **once the verdict is confirmed full-page-image amplification** — not while it is still the leading hypothesis — in this order:

1. **`wal_compression`** — compresses full-page images specifically. Directly targets the diagnosed cause, costs CPU at write time, and needs no checkpoint retuning. The value to recommend, by its current value in the collected set: **`off`** → `on` (the built-in `pglz` up to PostgreSQL 18; on 19 `on` picks the first of `zstd`, `lz4`, `pglz` the build has). **`pglz`, or `on` before 19** → on PostgreSQL 15+, `lz4` costs far less CPU than `pglz` for about the same ratio and `zstd` compresses more (for more CPU than `lz4`, still less than `pglz`), but only when the server was built with that library, which no tool shows — the user confirms it first (the `enumvals` of `pg_settings` for `wal_compression` list `lz4` and `zstd` only when the build has them); that move is the only compression gain left. On 13–14 there is no other method, so lever 2. **`lz4`** → `zstd` only when more ratio is worth more CPU, otherwise lever 2. **`on` on 19, or `zstd`** → no compression gain left: lever 2 (on 19, naming `lz4` explicitly only trades ratio for CPU, when the CPU spent on `zstd` is the concern). The lower-risk lever, and usually the one to lead with.
2. **Checkpoint spacing** — spacing checkpoints further apart reduces how often a page's first touch triggers a full-page image. Full-page-image volume scales roughly inversely with checkpoint spacing, so the gain is estimable; the cost is recovery time and disk. **Which parameter is the lever depends on what is triggering the checkpoints**: when they are *requested* and the interval test confirms the volume trigger, it is `max_wal_size`; when they are *timed* (`checkpoints_timed` dominates and the interval sits at `checkpoint_timeout`), it is `checkpoint_timeout`, and raising `max_wal_size` changes nothing. Name the one the counters point at.

## Charts

Charts sit in block 3 of the Response stack (after the Key points widget, before the textual summary — see `SKILL.md`). **Don't emit a chart `show_widget` call before the Key points widget.** Pick the most relevant chart type for each; don't default to one.

- Top wait events by session load with the WAL events highlighted (from `get_workload`). Wait-class palette — WAL waits are I/O-family blue; a WAL-lock event stays in the lock-family red only if the underlying class is a heavyweight lock, which it is not. Colour by class, not by name, and label each event with the spelling the instance actually reports (the PG ≤ 16 `WALSync`, not a `WalSync` copied from this file, on an older major).
- Top statements by WAL generated (from `get_top_queries`). **Consider a log scale or an explicit note** — when one statement carries 90%+ of the volume, a linear bar chart renders every other bar invisible, which understates rather than communicates.
- WAL bytes per row changed, per statement (derived). This is the discriminator chart and the most informative one in the analysis; it makes the amplification visible where the absolute-volume chart cannot.
- Checkpoint frequency over the window, or host write latency on the WAL mount (from `get_postgresql_metrics` / `get_system_metrics`).

Cap at 4 charts per response. No per-chart profile gate is needed here — the analysis itself is TECHNICAL only, so every chart in it is too.

## Full response stack — worked example (TECHNICAL, charts on)

The instance in this example runs **PostgreSQL 15**, so its IO-class events are spelled `IO:WALSync` / `IO:WALWrite` — the spelling the charts and tables below use, per *Reading the wait split*.

```
1. ## WAL analysis — <instance>, 01:00–05:00 local

2. show_widget call — Key points metric cards (single call, 5 cards):
     "WAL share — 71% of session load — WAL write contention dominant"
     "WAL from ranked statements — ≥ 44.3 GB — one statement carries 95.7%"
     "Amplification — 5.7 KB per row changed — 71× the instance's baseline"
     "HOT ratio — 99.99% — not a fillfactor problem"
     "Verdict — full-page images — checkpoints every ~87 s, volume-triggered"
   ↑ Block 2. First widget call. MUST precede any chart.

3. show_widget — Bar: top wait events (WAL events highlighted)
4. show_widget — Horizontal bar: top statements by WAL generated (log scale)
5. show_widget — Horizontal bar: WAL bytes per row changed, per statement
6. show_widget — Line: checkpoint frequency over the window
   ↑ Block 3. Up to 4 charts.

7. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. Most impactful first.

8. ### WAL verdict
   WAL-bound, write contention dominant (LWLock:WALWrite 52%, IO:WALSync 14%), and the
   volume is full-page images — rows are ~100 bytes so width is ruled out, the HOT ratio
   rules out the fillfactor branch, and ~165 requested checkpoints over four hours (one every
   ~87 s) match what max_wal_size would trigger at the window's WAL rate (44.3 GB of ranked
   WAL over four hours, a lower bound of ~3.1 MB/s), so they are volume-triggered.

9. ### Where the WAL comes from (statements)
   Table (Statement, WAL generated, Share, Per row changed, Notes).

10. ### Full-page-image exposure (tables)
    Table (Table, Updates · HOT ratio, Pages · fill factor, Size, Notes) — five columns, not
    seven: the ratio qualifies the updates and the fillfactor qualifies the pages, so each pair
    shares a cell (`12,400 · 99.9% HOT`, `8,210 · ff 100`), per the width pass in
    `references/communication-style-core.md`.

11. ### Checkpoint and configuration
    Table (Parameter/counter, Value, Read) — the checkpoints_req row carries the interval
    test in its Read cell ("every ~87 s ≈ (max_wal_size 512 MB ÷ 1.9) ÷ 3.1 MB/s, the rate a lower
    bound from the ranked statements: volume-triggered"),
    which is what lets the recommendation name max_wal_size rather than checkpoint_timeout.

12. ### Host write path   (only if the storage branch fired)

13. **What would you like to do next?**
```

## Full response stack — charts off

```
1. ## WAL analysis — <instance>, 01:00–05:00 local

2. ### Key points
   Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain

4. ### WAL verdict
   One-line answer.

5. Scaffold sections (### Where the WAL comes from, ### Full-page-image exposure,
   ### Checkpoint and configuration, and the two conditional sections).
   Where a chart would have sat, embed an inline `### Key observations` fallback
   table inside the relevant section (see *Chart fallback* in `references/visualization.md`).
   The per-row-WAL comparison is the one that must survive the rung change —
   it is the discriminator, not decoration.

6. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*).
