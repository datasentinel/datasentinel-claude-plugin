# Configuration review and parameter drift

> 🛑 **TECHNICAL only** — see *Infrastructure metrics — PLAIN-profile restriction* in `SKILL.md`. This analysis is not offered to, and not run for, a PLAIN profile. Its entry gate and redirect are in *When to use this* below.

Review of an instance's PostgreSQL parameter set — what it is configured to do, whether that matches the instance's shape and workload, and **what changed during a window**. *"Audit this instance's configuration"*, *"what parameters changed last night?"*, *"is this server sized correctly?"*, *"why does this instance behave differently from its siblings?"*, *"did someone change something before the incident?"*

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## Contents

- Two modes, one file
- When to use this
  - Entry gate — profile
- The funnel (the spine of this analysis)
- How to read a configuration set
  - Read the parameter sections' own documentation first
  - The cardinal rule — a non-default is not a defect
  - Version first, always
  - Parameter families, and who owns each
  - The three timeout parameters deserve their own attention
  - Reading the drift set
  - Cohort comparison (optional mode)
  - The per-tool `analysis_guide` wins
- Procedure
- Recommendation guardrails
- Charts
- Full response stack — worked example (Audit mode, TECHNICAL, charts on)
- Full response stack — charts off

## Two modes, one file

The same tool answers two genuinely different questions, and the mode decides the output template, not just the emphasis. **Determine the mode from the request before anything else.**

| Mode | The question | Cue | Window |
|---|---|---|---|
| **Audit** | *"Is this instance configured sensibly for what it is and what it does?"* | *"review the configuration"*, *"is this sized right?"*, *"audit the settings"* | Needed only to retrieve the set; a recent representative window is fine, and say which one you used |
| **Drift** | *"What changed, when, and did it explain the behaviour change?"* | *"what changed last night?"*, *"did someone touch the config before the incident?"*, *"why did this start on Tuesday?"* | **Load-bearing.** It must bracket the suspected change. Confirm it explicitly |

**A drift question with a performance symptom attached is usually `compare.md`'s job first** — that file compares two windows across load, wait mix, query set, *and* configuration, which is the right frame when the user is really asking *"why is it slower?"*. Route here instead when configuration is already the confirmed subject, or when `compare.md` surfaced a parameter change and the user wants it followed up.

## When to use this

- The user asks to **review, audit, or sanity-check an instance's settings**.
- The user asks **what changed** on an instance during a period.
- A `compare.md` regression surfaced a parameter change and the user wants it examined.
- The user asks why one instance behaves differently from others in the same cohort — see *Cohort comparison* below.

Route away when:

- **The question is about behaviour, not settings.** *"Is autovacuum keeping up?"* is `tables.md` — it reads the dead-tuple outcome. This file reads the autovacuum parameters. Both are legitimate; they answer different questions, and the behavioural one is usually what the user wants.
- **The subject is WAL or checkpoint pressure.** `wal.md` owns that funnel and reads the WAL parameter family in context. This file reports the same parameters as part of a whole-set review, but it does not diagnose WAL pressure.
- **Connections are saturating.** `diag.md` owns the differential. This file will report `max_connections`; it will not tell you whether the pool is the problem.
- **The user wants a general "why was it slow".** `workload.md`. Configuration is rarely the first answer, and leading with it invites tuning a healthy instance.

### Entry gate — profile

**Check the active profile before anything else in this file, including the instance and window steps.**

- **TECHNICAL** → proceed.
- **PLAIN** → **stop. Do not run this analysis, do not offer it, and do not name any parameter.** This is the most clear-cut gate in the skill: the entire output is GUC names and values, which `references/communication-style-plain.md` bans outright, and almost every action it produces is a server-side change a developer cannot make — and the few that are user-settable (`work_mem`, the timeouts, `jit`, `random_page_cost`, `synchronous_commit` all have `context = user`) are recommended to a developer from the query or workload analysis that evidences them, scoped to the application's own connections, never from a parameter review. Redirect to the symptom question — *"what is the application actually experiencing?"* — and route on the answer:

  | Answer | Route |
  |---|---|
  | Queries are slow or timing out | `workload.md` |
  | Something changed and it got worse | `compare.md` — it reports the configuration delta as a verdict |
  | Something is failing, cause unknown | `diag.md` |

  Never answer with *"you don't have access to that"*. If a configuration change genuinely explains their symptom, they receive that as a verdict — *"a database server setting changed on Tuesday and it explains the slowdown; raise it with whoever operates the server"* — via the escalation carve-out in `references/communication-style-core.md`. The finding reaches them; the parameter names do not.

  **The refusal must not name what it is refusing.** Other gated analyses can name their subject in a redirect — *"write-ahead log"* is a concept, not a parameter. Here the subject *is* the parameter set, so a redirect that mentions a GUC has already leaked. Ask the symptom question and route; say nothing about settings.

## The funnel (the spine of this analysis)

Deliberately short. One required call, three conditional ones.

1. **`get_postgresql_metrics`** — *the whole spine*. Returns the **collected** `pg_settings` parameter set (eight category patterns, not the whole catalog — `references/tools.md` → *The two parameter sections of `get_postgresql_metrics`* lists what is in it and what is not), the parameters that changed during the window, and the instance-level aggregates that give the settings context — including the **WAL directory footprint** (`wal_size`, from `pg_ls_waldir()`), the checkpoint counters, the connection counts, temp-file spill and the cache hit ratio. **In Drift mode this call is the entire analysis**; everything else is corroboration.
2. **`get_instances`** — *shape*. Almost always already in hand from instance selection. Carries the facts that decide whether a setting is sized correctly: `version` (defaults differ per major), `type` (primary or replica), `size`, `databases`, and — critically — `start_time` and `uptime`, which say whether a restart happened and therefore whether a restart-requiring change is actually in effect. Its `wal_size` is **WAL generated over the tool's own ~6 h window** (0 on replicas and Aurora), never the WAL directory size: the footprint every "WAL against data size" reading uses is the `wal_size` of `get_postgresql_metrics` (step 1). The two share a name and nothing else — `references/tools.md` → *Fields that are not what their name suggests*.
3. **`get_system_metrics`** *(conditional — memory or CPU parameters under review)*. Host RAM and CPU count. **No memory parameter can be assessed without it**: `shared_buffers` at 8 GB is generous on a 16 GB host and negligent on a 512 GB one. The bands that judgement uses are community rules of thumb for a self-managed host, not targets and not platform thresholds — say so when quoting them: `shared_buffers` around 25 % of host RAM, with little gained above about 40 % because the kernel page cache holds the rest of the working set (Aurora, which has no such page cache, ships a far larger default), and `effective_cache_size` 50–75 % of RAM, a planner estimate of shared buffers plus page cache that allocates nothing. A value outside its band is a question for the evidence — the cache hit ratio (a figure for PostgreSQL's own buffers, temporary tables included, never a disk one — `io.md` says when it may be read as a `shared_buffers` finding) or the plan choices it skews — not a finding by itself. If the review touches memory sizing and this call did not run, bound the finding or name the measurement — never guess the host.
4. **`get_workload`** *(conditional — concurrency or planner parameters under review)*. Observed concurrency and wait mix. Turns *"`max_connections` is 500"* into *"`max_connections` is 500 against a p95 of 212 connections and a peak of 19 active sessions"*, which is the difference between a fact and a finding — the connection count itself comes from step 1's `connections_and_wal` aggregates (`numbackends` summed over databases, idle sessions included); `get_workload` adds how many of those were doing anything. Headroom is read against `max_connections` **minus the reserved slots** (`superuser_reserved_connections`, 3 by default, plus `reserved_connections` on 16+), neither of which is collected — say "minus the reserved slots" rather than computing a refusal point you cannot read.

## How to read a configuration set

### Read the parameter sections' own documentation first

The reading gate in `SKILL.md` applies with unusual force here, because this analysis has almost no evidence beyond what these two sections carry. Before reading a single value, read the response's `context.sections` for the current-parameter set and the changed-parameter set, and take from it: **the key each set arrives under**, **the fields each entry carries**, and **which part of `pg_settings` the current set covers**.

Three things follow, none of which may be assumed:

- **Field availability decides the procedure**, not the other way round. *Reading the drift set* below states what may be claimed in each case rather than presupposing one shape.
- **Scope decides the claim.** The current set is a **curated subset**: the collector reads eight `pg_settings` category patterns — statistics, query tuning, autovacuum, the PostgreSQL 18 vacuuming categories (which hold the autovacuum, cost-delay and freeze parameters on 18), resource usage, extension (`Customized`), write-ahead log and the read-only preset options — and nothing else, while the *changed*-parameter diff runs over the whole of `pg_settings`. The list of what is and is not in the subset lives in `references/tools.md` → *Fields that are not what their name suggests* (the *collected parameters* row); re-read it rather than carrying it in your head. So this is a review of the parameters the platform returns — say so, and don't call it a full audit. An "audit" that silently covered a fraction of the parameter set is the failure this rule exists to prevent.
- **A parameter that isn't there is not zero, not unset, and not the default — and it is not necessarily collected at all.** `max_connections` (the value is in the connection aggregates, not the parameter set), `superuser_reserved_connections`, the three timeouts, `deadlock_timeout`, `log_lock_waits`, `shared_preload_libraries` and the whole replication family are outside the collected categories: when a finding needs one of them, **ask the user for the value** and label it as supplied, never as read. A parameter *inside* the categories that is missing is reported as not returned. The guardrail table bans filling gaps from a default table; this is where that ban starts.

### The cardinal rule — a non-default is not a defect

Most instances are non-default in several places, and most of those are deliberate. **Never flag a parameter as wrong because it differs from the default.** A finding requires evidence from *this* instance: a value that contradicts the observed workload, contradicts the host, contradicts the instance's own role, or changed without an accompanying explanation.

The failure mode this rule prevents is a review that reads as a lint report — twenty rows of "differs from default" that a DBA has to individually dismiss. Three evidenced findings beat twenty unevidenced ones, and the *Key findings* section should be short.

### Version first, always

Defaults change between major versions, and reviewing a parameter against the wrong default produces confidently wrong findings. Read `version` from `get_instances` before interpreting anything.

Two things this also surfaces, both worth reporting as their own findings when true:

- **An end-of-life major version.** No parameter tuning outranks it, and it belongs in `#### 1` of `### Key findings` with the upgrade as the action. Each major is supported for about five years from its first release and leaves support in November; compute the status from the major and today's date rather than from a remembered list (PostgreSQL 14, for instance, reaches end of life on 12 November 2026), and state the date you reasoned from.
- **Defaults that shifted in a later major** — a value that was a deliberate override on the old version may now match or contradict the current default after an upgrade.

**No table of per-version defaults lives in this file, deliberately.** It would age badly and there is no mechanism to keep it current, and a stale default table produces confidently wrong findings — worse than reasoning from evidence. Reason from the instance's own reported values and the workload evidence; where a default genuinely matters to a finding, name it explicitly as *"the default on this major version"* so the reader can check it. The same discipline applies to the **version card itself**: never write *"current major"* or *"no upgrade pressure"* from memory of which release is newest — the card states the major, whether it is still supported (by the five-year rule above), and how many minor releases behind the instance is only when the latest minor of that major is actually known. *"Supported major, minors behind unknown"* is a correct card; *"current major"* on a version that stopped being current two releases ago is a wrong one that reads as certain.

A second version trap: **a parameter that does not exist on the instance's major is not "unset".** `autovacuum_vacuum_insert_scale_factor`, `wal_keep_size` and `max_slot_wal_keep_size` appeared in PostgreSQL 13 (`wal_keep_segments` before that); `transaction_timeout` in 17; `autovacuum_worker_slots` in 18. Their absence from a PostgreSQL 12 set is the version, not a gap — and the two WAL-retention ones are outside the collected categories on every version anyway.

### Parameter families, and who owns each

Review by family. Each row names the evidence that turns a value into a finding, and which file owns the deeper analysis.

| Family | Parameters | Evidence that makes it a finding | Deeper analysis |
|---|---|---|---|
| **Memory** | `shared_buffers`, `work_mem`, `hash_mem_multiplier`, `maintenance_work_mem`, `autovacuum_work_mem`, `effective_cache_size`, `temp_buffers` — all collected | Host RAM (`get_system_metrics`); temp-file spill and cache hit ratio from the **`get_postgresql_metrics`** aggregates (the same call that returned the parameters) | `io.md` for spill |
| **WAL and checkpoint** | `max_wal_size`, `min_wal_size`, `checkpoint_timeout`, `checkpoint_completion_target`, `checkpoint_warning`, `full_page_writes`, `wal_compression`, `wal_buffers`, `synchronous_commit` — all collected | Checkpoint counters (requested vs timed, read against the WAL rate — a requested checkpoint is any non-timed one, not only a volume-triggered one); the WAL directory footprint (`get_postgresql_metrics.wal_size`) against data size | **`wal.md` owns this** — report the values, hand off the pressure question |
| **Autovacuum** | `autovacuum`, `autovacuum_max_workers`, `autovacuum_vacuum_scale_factor`, `autovacuum_vacuum_cost_limit`, `autovacuum_vacuum_insert_scale_factor` (13+), `autovacuum_naptime`, `autovacuum_worker_slots` (18+), and on PostgreSQL 19 `autovacuum_max_parallel_workers` (0 by default, which disables parallel index vacuuming in autovacuum; once it is raised, the `autovacuum_parallel_workers` storage parameter — -1 by default, inheriting it — can lower it for one table or set 0 to disable it there, never enable it on its own) and the five `autovacuum_*_score_weight` settings (`freeze`, `multixact_freeze`, `vacuum`, `vacuum_insert`, `analyze`; 1.0 each), which weight the score autovacuum ranks tables by — a non-default weight changes which table is vacuumed first, not how fast — all collected, with one caveat: from PostgreSQL 18 they sit in the new `Vacuuming / …` categories, which only an agent from October 2026 on collects — absent keys on an 18-or-later instance are a collector gap, not an unset family (`references/tools.md` → *Fields*, collected parameters) | Dead-tuple ratios and vacuum counters per table | **`tables.md` owns the behaviour** — this file owns whether the settings can produce it |
| **I/O** | `effective_io_concurrency`, `maintenance_io_concurrency`, `io_combine_limit` (17+), and from PostgreSQL 18 the asynchronous I/O settings `io_method` (`worker` by default; `io_uring` or `sync`), `io_workers` (18 only: PostgreSQL 19 removed it for a pool of I/O workers that sizes itself between `io_min_workers`, 2 by default, and `io_max_workers`, 8, with `io_worker_idle_timeout` (1 min) and `io_worker_launch_interval` (100 ms), all of them used only when `io_method = worker` — so an absent `io_workers` key on a 19 instance is the removal, not a collector gap), `io_max_concurrency` (documented default -1: the value returned is the one computed at start, at most 64), `io_max_combine_limit` — all collected, under `Resource Usage / I/O` from 18 and `Resource Usage / Asynchronous Behavior` on 13–17. From 18 both concurrency defaults are **16**, against 1 and 10 on 13–17, so a value is judged against the default of the instance's own major, never another's. `io_method`, `io_max_concurrency` and `io_max_combine_limit` take effect at server start, `io_workers` and the 19 worker-pool settings on reload, the rest per session | The I/O analysis's read latency and buffer misses; a default carried over from an older major after an upgrade | `io.md` |
| **Planner** | `random_page_cost`, `seq_page_cost`, `jit` (`off` by default from PostgreSQL 19, `on` before: `on` on a 19 instance was set on purpose, and its `source` says where), `default_statistics_target`, `plan_cache_mode`, `max_parallel_workers_per_gather` — all collected | Storage type implied by host disk metrics; observed plan choices | `query.md` for a specific plan |
| **Connections** | `max_connections` — **the value comes from the connection aggregates** (`connections_and_wal`), not the parameter set; `superuser_reserved_connections`, `reserved_connections` (16+), `idle_in_transaction_session_timeout`, `statement_timeout`, `lock_timeout`, `transaction_timeout` (17+), `deadlock_timeout`, `log_lock_waits` (its PostgreSQL 19 default: `locks.md`) — **not collected: ask for them when a finding needs them** | Observed peak concurrency from `get_workload`; blocking episodes | `diag.md` for saturation |
| **Replication** | `wal_level`, `archive_mode`, `archive_timeout` — collected (WAL category); `max_wal_senders`, `max_replication_slots`, `hot_standby`, `hot_standby_feedback`, `max_standby_streaming_delay`, `synchronous_standby_names`, `max_slot_wal_keep_size`, `wal_keep_size` — **not collected: ask** | Whether standbys actually exist (`get_replication_metrics`); WAL retention | **`replication.md`** |
| **Observability** | `track_io_timing`, `track_functions`, `track_activities`, `compute_query_id`, `pg_stat_statements.*` — collected; `log_min_duration_statement`, `shared_preload_libraries` — **not collected: ask** | Whether the skill's own analyses have the data they need | — |

**The observability row is worth its place.** When `track_io_timing` is off, the I/O timing figures every other analysis relies on (`blk_read_time`, `blk_write_time`, and on PostgreSQL 16+ the `get_postgresql_stat_io` timing columns) read **0** — the checkpoint write and sync times do not depend on it: the checkpointer records them on every version, so a real value there is real with `track_io_timing` off — they are present, not absent, so a reviewer who doesn't check the parameter reads a zero as "no I/O time" and misattributes the gap to a quiet window. Flag it as a monitoring-coverage finding, not a performance one, and say that enabling it is a **reload** (`context = superuser`), not a restart. Its cost is reading the OS clock around every timed I/O — cheap on most hosts, expensive on some (a virtual machine with a slow clock source, for instance) — so the recommendation tells the user to run `pg_test_timing` on the database host first. No tool returns that measurement: ask for it, and never state the overhead as known.

### The three timeout parameters deserve their own attention

`statement_timeout`, `lock_timeout`, and `idle_in_transaction_session_timeout` (and `transaction_timeout` on PostgreSQL 17+) are the parameters most often left unset on production instances, and their absence is what turns a single stuck session into an outage. **None of them is in the collected set** — the Connections row above — so their values are asked for, and the finding is written from the user's answer, labelled as such. Unset is a legitimate finding here **when the window shows blocking or long-running statements** — with the queue length and duration from that evidence as the justification. Unset with no such evidence is an observation, not a recommendation.

**Recommend them at the right scope.** The PostgreSQL documentation advises against setting `statement_timeout` and `lock_timeout` instance-wide in `postgresql.conf`, because they then also cut maintenance, backups and administrative sessions; the recommended scope is the role (`ALTER ROLE … SET`), the database (`ALTER DATABASE … SET`) or the application's own connections. All four have `context = user`, so the application can set them on its sessions without any server change — which is why `references/communication-style-plain.md` lists them as developer-owned at that scope. An instance-wide `idle_in_transaction_session_timeout` is the one of the four that is commonly reasonable as a global default, and even that goes in the recommendation with its scope named.

### Reading the drift set

What this section can establish depends on what the changed-parameter entries actually carry. Read their documentation first (see *Read the parameter sections' own documentation first*), then claim the strongest form the data supports and no more:

| What the entries carry | What may be stated |
|---|---|
| Old **and** new value | The change and its size — *"`work_mem` went from 4 MB to 256 MB"* |
| New value only | That the parameter changed, and what it is now. **Not** how far it moved, and no gain estimate that depends on the delta |
| A change timestamp | Where the change sits relative to the window and to `start_time` |
| No timestamp | *"changed somewhere within this window"* — still an answer to the question asked, with the granularity stated rather than implied |
| `pending_restart` | Whether the change is in effect, directly |
| No `pending_restart` | Name the parameter's `context` first — from the parameter itself, since the collected entries return the field empty (`references/tools.md` → *Fields that are not what their name suggests*, the `context` row): `sighup` (reload), `superuser`, `user` and `backend` values take effect on reload or per session, so uptime says nothing about them — the entry's presence in the changed set is the evidence it is live. Only for `postmaster` parameters infer from `start_time` / `uptime` — and **label it an inference**, not a reading |
| `source` | Where the value comes from — but **`configuration file` covers both `postgresql.conf` and `postgresql.auto.conf`**, so `ALTER SYSTEM` cannot be told from a file edit here, and no `sourcefile` is returned to separate them. State the origin as "a configuration file (`postgresql.conf` or `ALTER SYSTEM`)", and say that `pg_settings.sourcefile` on the server settles which |
| No `source` | Say where to look rather than naming a mechanism the data doesn't support |

Then, whatever the shape:

1. **Correlate with a restart — for the parameters that need one.** The deciding property is the parameter's **`context`**, named from the parameter itself because the collected entries return it empty (`references/tools.md`, the `context` row): a `postmaster` parameter (`shared_buffers`, `max_connections`, `wal_buffers`, `max_wal_senders`, `autovacuum_max_workers` before 18) is in effect only after a restart, so compare `start_time` and `uptime` from `get_instances` against the change; a `sighup` parameter (`max_wal_size`, `checkpoint_timeout`, the autovacuum thresholds, `autovacuum_max_workers` from 18) is live from the reload that recorded it, and uptime is irrelevant. Say which case applies rather than assuming the value is live — and never write "pending restart" for a reload-able parameter.
2. **Correlate with the behaviour.** A parameter change is only a finding when something changed with it. Pair it against the window's wait mix or, better, hand off to `compare.md` for a proper before-and-after.
3. **Correlate with monitoring events.** `get_annotations` over the same window can show a restart, a reconnection, or a collection gap around the change — useful context, and occasionally the explanation (a change recorded because the agent reconnected, not because anything was edited).
4. **Absence is a result.** *"No parameters changed during the window"* is a real answer to *"did someone change something?"* and should be stated plainly in one line. It closes a hypothesis, which is worth as much as opening one.

### Cohort comparison (optional mode)

*"Why does this instance behave differently from its siblings?"* is answered by running `get_postgresql_metrics` against several instances in the cohort and diffing the parameter sets.

- `get_postgresql_metrics` takes a **single-instance** `pg_instance` filter, so this is N calls, **batched in groups of 5** per the parallel cap in `SKILL.md`.
- Cap the comparison at a handful of instances. Beyond that, ask the user to narrow — a twelve-way parameter diff is a spreadsheet, not an analysis.
- Report only the parameters that **differ**, never the full matrix. The diff is the finding; the agreement is noise.
- Where instances share a host, note it: several monitored instances on one server compete for the same RAM, which changes how memory settings should be read.

### The per-tool `analysis_guide` wins

`get_postgresql_metrics` ships its own thresholds via the reading gate (see `SKILL.md`); follow them over the generic heuristics above when they conflict.

## Procedure

1. **Determine the mode** — Audit or Drift (see *Two modes, one file*). It decides the output template.

2. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known. Keep the `get_instances` row: `version`, `type`, `size`, `databases`, `start_time` and `uptime` are all read in step 5. Its `wal_size` is **not** read here — it is WAL generated over the tool's own window, and the directory footprint step 5 needs comes from step 4.

3. **Clarify the time window.**
   - **Drift mode** → the window is load-bearing and must bracket the suspected change. The standard rule (`SKILL.md` → *Step 3 — Choose an instance*, *Time window check*) applies unchanged.
   - **Audit mode** → the window only retrieves the parameter set. A recent representative window is fine — propose one and say why — but **still confirm it** rather than inventing one, and **state which window you used** when presenting, because the reader needs to know how current the set is. This file takes no exception to the time-window rule in `SKILL.md`; proposing a window and having it confirmed is not the same as assuming one.

   **No tool call until the window is confirmed** — given now, or inherited from this session's last confirmed window when the request continues that analysis, which counts as confirmed and is not re-asked (`SKILL.md` → *Time window check*).

4. **Fire `get_postgresql_metrics`** for the instance over the window. Read its `context` (sections, then `analysis_guide`) before its `metrics` — the reading gate applies, and here it also establishes the shape of the two parameter sections.

5. **Read version and shape first** — from the `get_instances` row already in hand: major version, primary or replica, data size, database count, and whether a restart falls inside or near the window; and from step 4's aggregates: the **WAL directory footprint** (`get_postgresql_metrics.wal_size`, reported as mean/p50…max over the window — quote the max, say so). Everything in step 6 is interpreted against these. ❌ Forbidden: reading `get_instances.wal_size` as the WAL directory — it is the volume generated over ~6 h, 0 on a replica, and a "91 GB WAL directory" built from it is a fabricated finding.

6. **Review by family** (see the table in *How to read a configuration set*), keeping only the parameters where evidence from *this* instance makes a value a finding. Discard the rest silently — an unevidenced non-default does not reach the output.

7. **Corroborate — conditionally.** Fire only the branches whose condition is met; batch them within the cap of 5.

   | Condition | Call | Question it settles |
   |---|---|---|
   | Any memory or planner parameter is in play | `get_system_metrics` | Host RAM, CPU count, storage character — without it, memory findings cannot be sized |
   | An I/O parameter is in play | `get_system_metrics` and, on 16+, `get_postgresql_stat_io` | Host read latency and `os_iowait`, and buffer misses by backend — whether the storage shows the stalls the concurrency settings address |
   | Connection, timeout, or concurrency parameters are in play | `get_workload` | Observed peak *active* concurrency and wait mix against the configured ceilings (the connection count itself is already in step 4's aggregates; the timeout values are not collected and are asked for) |
   | Drift mode, and a change is present | `get_annotations` | Restart, reconnection, or collection gap around the change |
   | Replication parameters look inconsistent with the instance's role | `get_replication_metrics` | Whether standbys or slots actually exist |

8. **If the parameter sections come back empty or partial** — say so in one line and do not reconstruct the set from other tools. Report what was retrieved, name what was missing, and offer to retry over a different window. Never present a partial parameter set as a complete audit; a reader will act on it as if it were.

9. **Synthesise** using the template for the active mode.

   **Audit mode:**

   ```markdown
   ## Configuration review — <instance>, parameter set as of <window>

   ### Key points
   2–6 headlines — label, value, qualifier. Always first. See *Key points* in `references/visualization.md`.

   ### Key findings
   One `#### <N> — <headline>` sub-block per evidenced finding, most impactful first:
   heading, `Evidence | Action` table, `> ### Expected gain` blockquote.
   Short by design. Three evidenced findings beat twenty unevidenced ones.

   ### Instance shape
   **Always present.** Version, role, data size, WAL directory size (from the
   `get_postgresql_metrics` aggregates), uptime, database count.
   The frame every finding below is read against — and the section that catches an
   end-of-life version, which outranks every parameter finding.

   ### Memory, planner and I/O
   Sized against the host, or an explicit note that the host was not retrieved.

   ### Write path and maintenance
   WAL, checkpoint and autovacuum families. Values and their read; hand off the pressure
   question to `wal.md` and the behaviour question to `tables.md` rather than answering both here.

   ### Concurrency and safety
   Connection ceilings against observed peaks; the three timeout parameters.

   ### Observability coverage
   Whether the settings the platform's own analyses depend on are enabled.
   A short section, and frequently the most immediately actionable one.
   ```

   **Drift mode:**

   ```markdown
   ## Parameter changes — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines. Always first.

   ### Key findings
   One `#### <N> — <headline>` sub-block per finding: heading, `Evidence | Action`
   table, `> ### Expected gain` blockquote. When a change explains an observed
   behaviour change, that is finding 1.

   ### What changed
   **Always present, including when nothing did** — *"No parameters changed during this window"*
   is the answer to the question asked, and it is stated in one line rather than omitted.
   Otherwise: the parameters, their values, when they changed, and whether a restart makes
   each one effective — each claim at the strength the returned fields support.

   ### Restart correlation
   Uptime and start time against the window. Which changes are live and which are pending,
   and whether that is read directly or inferred.

   ### Behavioural correlation
   What the window's load and wait mix did around the change — or an explicit statement that
   this file cannot establish causation from one window, with `compare.md` offered as the
   before-and-after that can.
   ```

   **TECHNICAL rendering.** Both templates follow the standard shape: the `### Key findings` section opens the textual summary — one `#### <N> — <headline>` sub-block per finding — and each scaffold section's body is that section's table. See `references/communication-style-core.md` → *Always prefer Markdown tables over prose*.

   **No PLAIN rendering exists** — the entry gate fires before step 1. If you are drafting numbered findings sections from either template, the gate was missed.

10. **Offer next steps** — 2–4 tied to what the review found, most impactful first, plus both standing report options. Candidates: hand off to `wal.md` if the WAL family looks undersized against the WAL directory footprint (`get_postgresql_metrics.wal_size`) and the checkpoint counters; to `tables.md` if autovacuum settings look unable to produce the observed dead-tuple state; to `compare.md` to establish before-and-after for a drift finding; to `workload.md` if a concurrency ceiling looks tight against observed peaks; compare against a sibling instance in the cohort.

## Recommendation guardrails

Specific to configuration; these override the generic rules where they conflict. Every action still carries its mechanism and expected gain per `references/communication-style-core.md`.

| Never | Why |
|---|---|
| Recommend a change because a value differs from the default | The cardinal rule. Without instance evidence it is a lint report, not an analysis |
| Recommend `fsync = off` or `full_page_writes = off` as a performance lever, or `synchronous_commit = off` without its scope and cost | The first two are data-integrity protections, not tuning knobs (`fsync = off` risks corruption after a crash; `full_page_writes = off` risks torn pages). `synchronous_commit = off` is different in kind: it **never corrupts data** — it risks losing the last few hundred milliseconds of *committed* transactions after a crash — and it is `context = user`, so it is legitimately set per transaction, session or role for work that can tolerate that (bulk loads, event ingestion). If it is warranted, the durability cost and the scope go in the same cell as the action; instance-wide `off` is the thing to flag |
| Recommend a memory parameter without the host memory figure | `shared_buffers` and `work_mem` are meaningless in isolation. Get the host, bound the recommendation, or name the measurement — never guess |
| Recommend `work_mem` globally when the evidence is one query spilling | `work_mem` is per sort or hash **operation** — one query can run several at once, and a hash operation gets `work_mem × hash_mem_multiplier` (2.0 by default since PostgreSQL 15) — under a parallel plan the leader and each worker each get that budget (a sort or a Parallel Hash splits the rows between them; a plain Hash under a Gather is built in full by every participant, so it needs the whole inner relation per budget, not a fraction), so one operation can claim it up to 1 + `max_parallel_workers_per_gather` times (collected; a sort at 200 MB with 4 workers can reach about 1 GB) — and all of it is multiplied again by concurrent backends, so a global raise multiplies several times over. Scope it to the role, the database, or the one statement: there is no per-statement GUC, so the statement scope is `SET LOCAL work_mem` inside that transaction, which the application can do itself (`context = user`) |
| Present a restart-requiring change as immediately effective | Say what it needs and when it will take effect. A recommendation whose activation is silently deferred looks like it failed |
| Report a parameter value the tool did not return | If the set came back partial, say so. Do not fill gaps from a default table or from the parameter's usual value |
| Recommend tuning ahead of an end-of-life major-version upgrade | The upgrade changes the defaults, the planner, and often the finding itself |

## Charts

This analysis is mostly textual, and that is correct — a parameter set is a table, not a series. **Do not manufacture charts to fill the block.** The chart rule in `SKILL.md` mandates a visual per analytics result; here the *Key points* block usually carries it and the scaffold tables do the rest.

Where a chart genuinely helps:

- **Configured ceiling against observed peak** — `max_connections` against peak connections (`connections_p95` and the max from the same aggregates; active sessions from `get_workload` are a lower bound, since idle connections hold slots too). The gap is the finding, and a bar makes it immediate. `autovacuum_max_workers` has **no observed counterpart in a window** — the collector samples no autovacuum concurrency (its ASH excludes autovacuum workers) — so don't chart it against one; the live snapshot in `maintenance.md` is the only place worker usage is visible, and from PostgreSQL 18 the parameter is reload-able (capped by `autovacuum_worker_slots`, which still needs a restart), which changes the action's cost.
- **A drift timeline** — parameter changes plotted against the window's session load, when both are present. This is the one chart that says something the tables cannot.
- **Cohort parameter divergence** — how many parameters differ per instance, when the cohort mode ran.

One or two charts is a complete answer here. Cap at 4 as everywhere; reaching 4 in a configuration review usually means something is being padded.

## Full response stack — worked example (Audit mode, TECHNICAL, charts on)

```
1. ## Configuration review — <instance>, parameter set as of 01:00–05:00 local

2. show_widget call — Key points metric cards (single call, 4 cards):
     "Version — 17.5 — supported major; minors behind not established"
     "WAL directory — 91.8 GB peak against 7.2 GB of data — 12.8× the data size"
     "Connection ceiling — headroom is ample against observed peak"
     "Observability — I/O timing enabled — analyses have their timing data"
   ↑ Block 2. First widget call. MUST precede any chart. The WAL figure is the
     max of get_postgresql_metrics.wal_size over the window — never the
     get_instances field of the same name, which is WAL generated over ~6 h.
     The version card names the support status, never "current" or "latest".

3. show_widget — Bar: configured ceilings against observed peaks
   ↑ Block 3. One chart is a complete answer for an audit.

4. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain

5. ### Instance shape
   Table (Attribute, Value, Read).

6. ### Memory, planner and I/O
7. ### Write path and maintenance
8. ### Concurrency and safety
9. ### Observability coverage

10. **What would you like to do next?**
```

## Full response stack — charts off

```
1. ## Configuration review — <instance>, parameter set as of <window>

2. ### Key points
   Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Same shape as the charts-on stack — the rung changes the visuals, never
     the findings layout.

4. Scaffold sections per the active mode's template.
   The ceilings-against-peaks comparison becomes an inline `### Key observations`
   table inside ### Concurrency and safety.

5. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*).
