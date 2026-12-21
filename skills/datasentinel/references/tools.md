# Datasentinel tools reference

Full parameter reference for every MCP tool this skill uses. Load this file when you're about to construct a tool call and need the exact argument names, defaults, or accepted values.

The main SKILL.md has a short selection guide (which tool for which situation) — this file is the authoritative reference for *how to call them*.

---

## Authentication

### `check_token_and_user`
The identity check: reports who the authenticated connection belongs to. The host authenticates the connection with OAuth 2.1 and sends the bearer token on every call; this tool reads it.

**Parameters:** none. (No tool of this server takes a token argument.)

**Returns:**
- `email`
- `user` — the Grafana login for a session token, the email for an OAuth token. Never displayed: the `whoami` banner shows `email` only (`SKILL.md` → *The extended banner — `whoami`*)
- `user_profile` — `data admin` or `developer` (lowercase, as stored — the platform's role names; they map to this skill's TECHNICAL / PLAIN profiles, and `technical` / `plain` are accepted too — match case-insensitively)
- `datasentinel_privilege` — `admin`, `read write` or `read` (lowercase, as stored)
- `real_time_access` — boolean; whether the user has live 360 access
- `expire_time` — `YYYY-MM-DD HH:MM:SS` (UTC); the host refreshes the token before it expires, so this is informational
- `client_id` — the OAuth client the token was issued to (`static` for a token configured directly in a client's settings)
- `token_kind` — `oauth` (host login flow), `access` (long-lived token configured by an administrator) or `session`

**Needs authentication / 401.** When the host reports the server as unauthenticated or the call is refused with an authentication error, the connection has not completed the OAuth login (or its refresh token expired): follow `SKILL.md` Step 2b and display the instructions from `references/token.md`. Never ask for a token or credentials in the conversation.

**MCP add-on gate.** If the response says the MCP add-on is not enabled for this license, the licence does not include the MCP option and no analytical work can proceed. Relay the message to the user and stop the current flow — only the commands that make no tool call (`help`, `version`, `platforms`) stay available; `status` is gated too, since every tool is authenticated. Full rule in `SKILL.md` (Step 2a) and the error-handling bucket below.

---

## Platform status

### `get_platform_status`
Current status of all Datasentinel services.

**Parameters:** none. Authenticated like every other tool: an unauthenticated connection gets a needs-authentication / 401 outcome here first — see `SKILL.md` Step 1 and Step 2b.

**MCP-only — no HTTP substitute.** This tool is the only way to obtain platform status. Never replace it with `curl`, `Invoke-WebRequest`, or any direct request to the Datasentinel host, and never treat the host URL from an MCP client config as a callable endpoint — not as a fallback, not as a liveness check. If the tool isn't visible, discover it or report the connection problem; see *The MCP tools are the only channel* and Step 1 in `SKILL.md`. A tool that can't be reached says nothing about whether the platform is up — don't report an outage you haven't observed.

---

## Instances

### `get_instances`
List of monitored PostgreSQL instances. Time window is automatically now−6h → now (rounded up). Use this to help the user pick a valid instance name.

**Parameters:** none.

**Returns** the `{context, metrics}` envelope — `sections` and an `analysis_guide`, like every other tool; what makes it a partial case is that its rows are an inventory, not metrics:

```json
{ "context": { "sections": { "instances": "<field reference>" } },
  "metrics":  { "instances": [ ... ] } }
```

The instance array is under **`metrics.instances`** (not the top level). Each instance carries:

- `pg_instance` — identifier in `server@instance` format; **this is the value to put in the `filters` argument of the metric and report tools**.
- `server`, `port`, `type` (primary or replica).
- `version`, `start_time`, `uptime`.
- `block_size`, `size` (total bytes of all databases), `databases` (list of `{database, size}`).
- `wal_size` — WAL **generated** over the tool's own ~6 h window (the sum of the per-cycle LSN deltas), in bytes. It is a volume for that window, not the on-disk WAL footprint: that one is `wal_size` in `get_postgresql_metrics` (`pg_ls_waldir()`, reported as mean/p50…max). Replicas and Aurora instances report `0`, so never read it as "this replica generates no WAL".
- `tags` — JSON string of user-defined metadata (`application`, `environment`, `datacenter`, `provider`, `location`, …); usable as additional filter tags.
- `agent_less` (true = agentless via the dispatcher; false = local agent), `agent_version` — a semver string (`4.0.0`). **4.0.0 is the recommended floor for assistant use**, compared numerically on major, minor and patch; an empty value is *unknown*, never old. The `datasentinel_analytics` helper ships in the agent release and is deployed per database by an operator; **no field of this tool says whether it is installed** — only the table and plan tools show that, when they run. The reading is made once per resolved instance, never on the inventory listing or the fleet ranking (`SKILL.md` → *Choose an instance*, step 10, *Agent version check*).
- `last_collection_time` — timestamp of the most recent successful metric collection. A value far behind *now* means collection has **stopped** for that instance — a cue to offer the monitoring-annotations analysis (`references/analyses/annotations.md`).

---

## Analytics tools

Query monitored data without generating a PDF. Use for interactive investigation — workload, blocking, top queries, table/index hot spots, instance-level stats, OS pressure.

### Shared required parameters

All analytics tools accept:

| Parameter | Required | Notes |
|---|---|---|
| `from_time` | yes | Start of window, e.g. `"2024-01-01 14:00:00"` |
| `to_time` | yes | End of window; must be within 24h of `from_time` |
| `filters` | yes | Must include at least `{"tag": "pg_instance", "value": "<instance_name>"}`. **Two exceptions:** `get_workload_summary` (a cohort or the whole fleet, see *Cohort filters*) and `get_annotations` (fleet-wide monitoring health, `references/analyses/annotations.md`) accept an empty list `[]`. The server itself accepts `[]` on every analytics tool (RBAC still restricts the rows); the single-instance rule is this skill's policy, for response size and attribution, not a server constraint — so a tool call with `[]` outside those two is a skill defect, never "the server allowed it" |
| `utc_time` | no | Default `false` (local time). Set to `true` only if the user explicitly provides UTC. Never ask. **One documented exception:** windows the skill *computes* from the current time instead of asking — the real-time snapshot (`references/analyses/real-time.md`), and the "now" cases of `diag.md` and `maintenance.md` that borrow its rule — run with `utc_time = true`, because they derive from the current UTC timestamp. Inside that exception, the previous-completed-hour fallback for `get_top_tables` stays **local** (`utc_time = false`), because table snapshots sit on the local hourly grid (*Real-time relation routing* below) |

### Per-tool reference

| Tool | Description | Extra parameters |
|---|---|---|
| `get_workload` | Average Active Sessions — session load by wait event, by username, by query | — |
| `get_workload_summary` | Condensed AAS summary grouped by instance and wait event — one InfluxDB call, instances ranked busiest-first. Lightweight alternative to `get_workload`, ideal for surveying **multiple** instances or a tag-defined cohort at once | `top_events` (default 15, range 1–50) — maximum wait events detailed per instance, the tail rolled up into an `others` entry; see *Cohort filters* below — `filters` **may be empty** |
| `get_current_sessions` | Live active sessions (queries the agent directly — no window) | `pg_instance` *(required)* — `server@instance`, e.g. `myhost@:5432` |
| `get_current_blocking_sessions` | Live blocking sessions (queries the agent directly — no window) | `pg_instance` *(required)* |
| `get_current_progress_operations` | Live in-progress maintenance ops (VACUUM, VACUUM FULL / CLUSTER, index build/rebuild, ANALYZE, COPY) from `pg_stat_progress_*` — no window. **Coverage is the agent's, by major version:** nothing at all below PostgreSQL 12, VACUUM only on 12, VACUUM / CLUSTER–VACUUM FULL / index creation / ANALYZE from 13, COPY from 14 (a `COPY (query) TO` is never listed). On PostgreSQL 19 or later a `REPACK` is listed as `Cluster / Vacuum full` with `command` `CLUSTER` or `VACUUM FULL` (the agent reads the compatibility view): only `query` says `REPACK` or `CONCURRENTLY` (`references/analyses/maintenance.md` → *On PostgreSQL 19 or later*). An empty list means nothing *the agent can see* is running — normal on a covered version, meaningless below 12. On PostgreSQL 13 an agent from before October 2026 returns an **error** instead of a list (a defect in its summary query): relay it as a collector fault, never read it as "nothing running". The fields are the tool's own (`scanned`, `vacuumed`, `scanned_pct`, `index_vacuum_count`, `num_dead_tuples` on every version, `lockers_total` / `current_locker_pid`, `bytes_processed` / `processed_pct`, …), never the catalog's column names, and every percentage is integer-truncated | `pg_instance` *(required)* |
| `get_current_execution_plan` | Run EXPLAIN for a SQL query (no window) and return the plan text — estimates only, nothing executed. The plan is built **as the helper function's owner**, with that role's `search_path`, row-level security and per-role settings, so an unqualified name in the paste is the first suspect when the plan differs from the application's. **The tool prepends `EXPLAIN` itself** — `query_text` never carries the verb, and `(GENERIC_PLAN) ` is the only option ever passed, as a prefix on the statement. Which statements are admissible (SQL the user pasted, or the captured normalised statement on **PostgreSQL 16+ only**), when the prefix is needed and confirmed, and when a live plan may be proposed: `references/analyses/plan.md` → *Building `query_text`*; the decision is `SKILL.md` → *Real-time access control* → *Live EXPLAIN — pasted SQL, or a generic plan on PostgreSQL 16+*. Never `$n` placeholders without the prefix, never substituted values. **Helper absent in the target database** → the call fails with an error naming `datasentinel_analytics`: relay it as *the helper is not installed in that database* — it is per database, so another database of the same instance may carry it, but never switch `database` silently and never retry — give the one advice line (`SKILL.md` → *Choose an instance*, step 10, *Agent version check*) and offer the captured-plan route; never read it as a planner, permission or syntax error | `pg_instance`, `database`, `query_text` *(all required)* — `database` from the query's profile, else ask |
| `get_current_table_metrics` | Live on-demand table/index/column metrics for **one** table (counters, sizes, index columns, plus bloat / column stats / extended stats when `datasentinel_analytics` is installed) — no window; counters are cumulative since last stats reset | `pg_instance`, `database`, `relname` *(required)*; `schema` (default `"public"`) |
| `get_blocking_scenarios` | Blocking scenarios — holders, blocked sessions, locks held, locks waited on. **Sessions for every lock type, lock rows for most**: the collector's session query pairs waiters and holders over every lock type, so the holder and blocked sessions of a row-level or `CREATE INDEX CONCURRENTLY` chain are recorded; its lock query keeps only locks whose `pg_locks.database` is set, so `transactionid` and `virtualxid` have **no lock row** while `tuple`, `page`, `extend` and advisory locks do. A hot-row pile-up therefore shows its sessions and its `tuple` rows but not the first waiter's `transactionid` lock; the live counterpart `get_current_blocking_sessions` shows everything. Rows are keyed by `lock_id`, not pid, and the `pending_locks` list is one snapshot taken at the holder's `detection_time`, which can predate the window. Holders are sampled **once a minute** and recorded only past the lock-monitoring delay (30 s by default), so a block that lasted under ~90 s can be missed | — |
| `get_postgresql_metrics` | Aggregated stats per instance, PostgreSQL parameters that changed during the period, and the **collected** `pg_settings` subset (eight category patterns — see *The two parameter sections* below) | — |
| `get_postgresql_stat_io` | `pg_stat_io` I/O statistics per instance, broken down by `backend_type` / `object` / `context` (reads, writes, hits, evictions, extends, fsyncs, …). **PostgreSQL ≥ 16 only** — `pg_stat_io` was introduced in PG 16; returns empty for older instances | — |
| `get_system_metrics` | OS metrics for the hosts: CPU, memory, swap, network, disk I/O (`server` section), plus latest **filesystem usage** per mount — total/used/free/percent (`file_systems` section, point-in-time snapshot) | — |
| `get_replication_metrics` | Streaming-replication lag, both directions: `outgoing` (per-WAL-sender write/replay lag in **seconds** + unreplayed WAL backlog in **bytes**), `incoming` (standby replay backlog in bytes, replay delay in seconds, replay-paused flag), and `outgoing_percentiles` (per-sender lag distribution — mean + p50/p75/p90/p95 over the window). `outgoing` is **every row of `pg_stat_replication`**, keyed by `application_name` and unfiltered: a logical-replication walsender appears beside the physical standbys **with its own write and replay lag and backlog** (the subscriber's apply progress, from its feedback — a lagging subscriber reads exactly like a lagging standby), a running `pg_basebackup` appears with a 0 backlog (`replay_lsn` is NULL), and a cascading standby lists its own downstream senders. Only `application_name` says which kind a row is; the numbers do not. A dead standby is not a lagging row but a **vanished** one (its walsender ends after `wal_sender_timeout`). **Each `outgoing` and `incoming` row is the last sample inside the window and carries no timestamp of its own:** on a long window it can be hours old, and a sender that disconnected partway through keeps its last row for the whole window, looking like a live one — so a row is cited as *the last sample in the window*, never at a clock time, and a narrower window is what dates it. A NULL lag column (idle primary, no new WAL to measure) is stored as **0**, so 0 also means "nothing to measure", never only "caught up". An empty `outgoing` = no WAL sender. `incoming` is **never empty on a standby**: the agent runs its replay query whenever the instance is in recovery, and a standby fed by `restore_command` alone (no walreceiver) reports **0 backlog and 0 delay** there — so a zero `incoming` row whose instance has no matching `outgoing` row on any primary may be archive-fed, not caught up | — |
| `get_annotations` | Datasentinel monitoring annotations (lifecycle + collection-error events) over the window — use to explain gaps, drops, or flatlines in the metric tools. Returns at most the **50 most recent annotations per instance**, newest-first; `time` is **UTC ISO 8601**, unlike every window argument, so convert before placing an annotation on another tool's local-time axis. Accepts `filters = []` for a fleet-wide monitoring-health review | — |
| `get_top_queries` | Top SQL by execution stats plus a per-instance summary. **The platform filters before `pg_stat_statements` does**: the agent records a statement in a cycle only when it reached **2 calls or 1 s of total time** in that cycle, stops recording *new* statements once the instance's **daily statement limit** is reached, and may store an empty `text`. A statement "appearing" or "disappearing" between windows is checked against those three before `pg_stat_statements.max` eviction or a stats reset | `by` (see below); `limit` (default 20, range 1–100) |
| `get_query_details` | One query in detail: exec stats, full SQL, session load by wait event type and wait event, execution plans and plan metrics over the window | `query_md5_id` *(required)* |
| `get_top_tables` | Top tables ranked by `by` and top indexes ranked by `index_by`; each table row carries a nested `indexes` list with its own index stats, plus per-column statistics (`col_stats`) and extended statistics objects (`extended_stats`) when present | `by`, `index_by` (see below); `limit` (default 50, range 1–100) |
| `get_table_details` | Deep-dive on **one** table over the window: aggregated `pg_stat_tables` metrics for the table plus per-index `pg_stat_indexes` metrics for every index on it; the table row also carries per-column statistics (`col_stats`) and extended statistics objects (`extended_stats`) when present | `database`, `relname` *(required)*; `schemaname` (default `"public"`) |

### Fields that are not what their name suggests

The tool responses carry a few keys whose name invites the wrong reading. The per-tool
`analysis_guide` repeats these where they matter; this is the short cross-tool list.

| Where | Field | What it really is |
|---|---|---|
| `get_instances` | `wal_size` | WAL **generated** over the tool's own ~6 h window; 0 on replicas and Aurora. The WAL directory footprint is the `wal_size` of `get_postgresql_metrics`. |
| `get_postgresql_metrics` | `wal_size`, `wal_fs_*` | `wal_size` is the `pg_wal` directory footprint (`pg_ls_waldir()`, 0 before PG 10), the figure every "is WAL filling the disk" reading uses; `wal_fs_*` is the filesystem under it, 0 on agentless hosts. |
| `get_postgresql_metrics` | `checkpoints_req`, `checkpoints_timed`, `checkpoint_write_time`, `checkpoint_sync_time`, `buffers_checkpoint`, `buffers_backend`, `buffers_backend_fsync`, `blk_read_time` | The platform keeps the **pre-17 key names on every version**. On **every** version `checkpoints_timed` also counts checkpoints *skipped* for lack of WAL activity (PostgreSQL 18's `num_done`, which separates them, is not exposed). On PostgreSQL 17+ the checkpoint counters and timings come from `pg_stat_checkpointer` (`num_requested` / `num_timed` / `write_time` / `sync_time`); `buffers_backend` and `buffers_backend_fsync` are **always 0 by construction** there (PostgreSQL 17 removed them with no replacement), and `buffers_checkpoint` is filled from `pg_stat_checkpointer.buffers_written` by agents from October 2026 on and is 0 on older agents. A 0 in those on 17+ is "not collected": the backend-write signal on 17+ is `get_postgresql_stat_io` → `client backend` `writes` / `fsyncs`. Never introduce `num_timed`, `num_requested` or `shared_blk_read_time` as field names — they are not the platform's keys. |
| `get_postgresql_metrics` | `connections_*` | `pg_stat_database.numbackends` summed over databases, with no `backend_type` split (physical walsenders and background processes are not counted; logical walsenders, autovacuum workers and parallel workers, all connected to a database, are). Headroom is read against `max_connections` **minus the reserved slots** — `superuser_reserved_connections` (3 by default) and, on 16+, `reserved_connections` (0 by default) — neither of which is collected, so say "about N minus the reserved slots" rather than computing the refusal point. The client-backend-only count exists only in `get_current_sessions`. |
| `get_postgresql_metrics` | collected parameters | **Eight `pg_settings` category patterns only**: `Statistics%`, `Query Tuning%`, `Autovacuum%`, `Vacuuming%`, `Resource Usage%`, `Customized%` (extension GUCs such as `pg_stat_statements.*`), `Write-Ahead Log%`, `Preset Options%`. `Preset Options%` brings the read-only values fixed at build or start — `shared_memory_size` and `shared_memory_size_in_huge_pages` (15+), `huge_pages_status` (17+), `data_checksums`, `block_size`, `wal_segment_size` — and an agent from before October 2026 lacks it, so those keys are absent there: a collector gap, not a missing value. `Vacuuming%` exists because PostgreSQL 18 moved the autovacuum and `vacuum_cost_*` parameters out of `Autovacuum` / `Resource Usage` into new `Vacuuming / …` categories: an agent from before October 2026 lacks the pattern and collects **none of them on an 18-or-later instance**, so an absent `autovacuum_*` key there is a collector gap, never "unset". The same categories also bring in the freeze and truncate parameters (`vacuum_freeze_*`, `vacuum_multixact_*`, `vacuum_failsafe_age`, `vacuum_max_eager_freeze_failure_rate`, `vacuum_truncate`), which are readable only from 18 on and were never collected before. So `shared_buffers`, `work_mem`, `hash_mem_multiplier`, `maintenance_work_mem`, `autovacuum_*`, `vacuum_cost_*`, `random_page_cost`, `effective_cache_size`, `default_statistics_target`, `jit`, `plan_cache_mode`, `track_io_timing`, `max_wal_size`, `min_wal_size`, `checkpoint_*`, `wal_buffers`, `wal_compression`, `full_page_writes`, `synchronous_commit`, `archive_mode` *are* readable. **Not collected, so asked for, never assumed:** `max_connections` (only the value in `connections_and_wal`), `superuser_reserved_connections`, `statement_timeout`, `lock_timeout`, `idle_in_transaction_session_timeout`, `transaction_timeout`, `deadlock_timeout`, `log_lock_waits`, `max_locks_per_transaction` (both defaults changed in PostgreSQL 19: `references/analyses/locks.md`), `shared_preload_libraries`, `max_wal_senders`, `max_replication_slots`, `wal_keep_size`, `max_slot_wal_keep_size`, `hot_standby_feedback`, `max_standby_streaming_delay`, `synchronous_standby_names`, `data_checksums`. Each entry carries `source` but **not** `sourcefile`, and `source` is `configuration file` for `postgresql.conf` and `postgresql.auto.conf` alike, so `ALTER SYSTEM` cannot be told from a file edit here. |
| `get_postgresql_metrics` | collected parameters, `context` | Each entry carries a `context` field, but the platform returns it **empty** (observed on every entry): a parameter's reload-or-restart class is never read from the response. It is fixed per parameter in PostgreSQL, so state it from the parameter itself, and ask for an extension's or an unfamiliar parameter's. |
| `get_workload`, `get_workload_summary`, `get_query_details` | wait events | Samples are **active sessions only** (`state = 'active'`): an `idle` or `idle in transaction` backend is never sampled, so an idle-in-transaction pileup adds nothing to any wait event, `Client:ClientRead` included, and is visible only in the live `get_current_sessions`; `Activity`-class waits (idle background processes) and autovacuum workers are excluded at collection. A backend with `wait_event IS NULL` (running on CPU) is stored as the platform's pseudo-event **`CPU:CPU`** — there is no `ActivelyRunning` code, and there is no `WAL` wait-event type either (WAL pressure spans the `IO`, `LWLock` and `IPC` types). Event names are stored **exactly as the running major reports them**: see *Wait-event names — spelling by version* below. |
| `get_workload`, `get_workload_summary` | `samples` (both), `samples_total` (`get_workload_summary` only) | Counts of sampled active sessions, one sample per session per 10 s (the agent samples every 10 s). Their size grows with the window, so they are never printed as such: rank and share on them, and derive **average active sessions = samples ÷ the number of 10 s buckets** in the window (`references/communication-style-core.md` → *Raw sample-count suppression*). |
| `get_system_metrics` | `load_avg_1m` | The **only** load average collected (no 5 / 15 min values), rounded to a whole number; it counts runnable *and* uninterruptible-sleep tasks, so it is not a run queue. `steal` is not collected, and disk I/O is every block device combined — there is no per-device latency. |
| `get_system_metrics` | `server` section | **Empty** means no OS monitoring at all (no agent, no `system_stats` extension). **Present on an agentless host** means the `system_stats` extension: CPU, load and memory totals are real, but `mem_perc`, `swap_perc`, `mem_active`, `mem_inactive`, `mem_shared`, `mem_buffers`, `swap_in` and `swap_out` are always 0 and `mem_available` repeats `mem_free`, so swapping cannot be seen there. `cores` / `cpus` count sockets and cores, not SMT threads. |
| `get_replication_metrics` | `outgoing[]` rows, `replay_paused` | One row per `pg_stat_replication` entry, unfiltered (see the per-tool row above). `replay_paused` is `pg_is_wal_replay_paused()`: the pause **requested**, not necessarily reached — on PG 14+ only `pg_get_wal_replay_pause_state()`, which no tool runs, tells the two apart. |
| `get_top_queries`, `get_query_details` | `wal_bytes` | From `pg_stat_statements` WAL columns, **PG 13+ only**: 0 on every statement below 13 is "not collected". No tool returns `wal_fpi` or `wal_records`. |
| `get_top_tables`, `get_table_details` | `col_stats`, `extended_stats` | Read as the **last** hourly value over `to_time − 2 days … to_time`, ignoring `from_time`; both are **withheld on the first monitoring pass after a connect**, so a freshly monitored instance shows neither for up to an hour. The `datasentinel_analytics` helper that produces them is `SECURITY DEFINER`: `pg_stats` visibility is the helper **owner's**, not the monitoring role's, so an empty `col_stats` on a table with rows means *never analysed* (or a table the owner cannot read), not a monitoring-privilege gap. |
| `get_postgresql_stat_io` | `op_bytes`, `object = wal` rows | `op_bytes` is kept on PG 18 as one cumulative byte counter (the catalog's `read_bytes` / `write_bytes` / `extend_bytes` are not exposed). Rows with `object = wal` exist only on **PG 18+** — the tool's own section text says 16, which is the version `pg_stat_io` appeared, not the version WAL joined it. `fsyncs` is populated only in context `normal`. On **PG 18** the `io worker` rows of the asynchronous I/O subsystem appear and can read **all zero** while the reads stay attributed to the backend that needed them (observed with `io_method = worker`): an empty `io worker` row is not missing I/O. |
| `get_query_details` | `min_time`, `max_time` | Extremes of the **per-cycle average**, not of single executions. A narrow gap proves nothing about plan stability. Use `time_per_call` for the average call. |
| `get_query_details` | `load_aas_percentiles` | The statement's concurrent active sessions per 10 s bucket (one sample per bucket): `max` is its peak concurrency and `sum` ÷ buckets its average. The section text's *"NOT average active sessions … about ten times the concurrency"* describes a one-second sampler the agent does not run. |
| `get_query_details` | `execution_plans[].queryid` | Present but **never populated**. A statement's `pg_stat_statements` query ID is read on the instance, or from the `queryid` of a session running it in `get_current_sessions` (`real_time_access` only; `0` there means `compute_query_id` is off — no ID); `references/analyses/query.md` → *Pinning a plan — PostgreSQL 19 plan advice* needs it. |
| `get_query_details` | `execution_plans` | Carries **no cost field**; compare plans on `time_per_call` and block counts. `plan_text` is **estimates only** unless the instance's `pg_store_plans.log_analyze` is on — the documented configuration leaves it off, and the tool's own `analysis_guide` says so: no `actual rows`, no `loops`, no node timings (timings need `log_timing` on as well). An estimate-vs-actual reading is made only from a plan text that carries `(actual …)` figures. |
| `get_top_queries` | `perc_90/95/99` | That is the key name (not `percentile_90`), and they are percentiles of per-cycle averages. |
| `get_top_queries` | `pg_instance`, `queryid` | Corrupted by the aggregation across users and instances; use `query_md5_id`. |
| `get_workload`, `get_workload_summary` | `avg`, `min`, `max`, `p75`…`p99` | Concurrent active sessions at the 10 s sampled instants, not ten times them. `avg` is floored over every bucket including empty ones, so it is 0 for most events: an average is computed as `samples` ÷ buckets instead. `min` is 0 as soon as one bucket was empty. Never call an event bursty by comparing `p95` with `avg`. |
| `get_top_tables`, `get_table_details` | `age_txid` | The wraparound signal; there is no `age_relfrozenxid` key. There is no `operations` key either: add the four DML counters. |
| `get_top_tables`, `get_table_details` | `relkind` | A word, not the catalog letter: `table` on a plain table, `partitioned table` on a partitioned one (the tool's own section text lists the kinds). A test against `r`, `p` or `m` matches nothing. |
| `get_top_tables`, `get_table_details` | `parent_table` | `pg_partition_root`, the row's **own** name otherwise: it names a parent only on a declarative partition, never on a classic inheritance child or parent. The inheritance signal is `col_stats`: a column listed twice on a row means the table has children, because the `pg_stats` rows with and without inherited values are both kept (flag dropped) and the inherited ones exist only on a parent. The signal is sufficient, never necessary: an empty parent, or one never analysed recursively, shows each column once or not at all. `relhassubclass` and `pg_inherits` are not returned. |
| `get_top_tables` | `top_indexes[].columns` | Always empty; the populated copy is in the nested `top_tables[].indexes`. |
| `get_top_tables` (nested `indexes`), `get_table_details` (`indexes`) | `columns`, `index_type` | The plain table columns of the index in key order, as one string, and the access method (`btree`, `brin`, …). Built from column numbers on every tool, so expression keys are dropped (an all-expression index keeps its entry here with `columns` and `index_type` empty; on the live tool it has no `index_columns` row), a partial index's `WHERE` clause is never shown, and INCLUDE columns follow the keys as if they were keys: a column listed first may sit behind an expression key. Both tools populate them; a server that predates the field returns them empty from `get_table_details`, so empty on every entry means *not visible* (old server, or only expression indexes), never *no index*. |
| `get_current_table_metrics` | `indexes[]` vs `index_columns[]` | The `indexes` rows carry counters only; `columns` and `index_type` sit in the separate `index_columns` list, joined on `tag_indexrelname`. `columns` has the same three gaps as the windowed list above (expression keys dropped, no `WHERE` clause, INCLUDE columns listed as keys). |
| `get_current_table_metrics` | `relkind` | The catalog letter (`r` table, `p` partitioned, `m` matview), unlike the windowed tools' word form above. |
| `get_top_tables`, `get_table_details`, `get_current_table_metrics` | `last_analyze`, `last_autoanalyze`, `last_vacuum`, `last_autovacuum`, `last_idx_scan` | A single space means *never* on every tool, the windowed rows included; read it as absent, not as a timestamp. `last_idx_scan` is a **per-index** field (the index rows of all three tools) that exists from PostgreSQL 16: below 16 it is empty on every index and means *not collected*, never *never scanned*. |
| `get_top_tables`, `get_table_details` | `reloptions` | The table's storage parameters as one string (`fillfactor=100, autovacuum_vacuum_cost_delay=20`). A per-table `autovacuum_*` value there **replaces** the instance value for that table — a per-table cost setting also takes its worker out of the shared budget — so it is read before the instance default is named as the lever (`references/analyses/tables.md` → *Autovacuum keeping up = dead tuples not growing unbounded*). Empty means no per-table override. |
| `get_current_table_metrics` | `table_bloat`, `index_bloat`, `size`, `relpages` | Null, empty and 0 for a partitioned parent (`relkind` `p`) even with the helper available, because the parent stores no rows. Never read that as *helper absent*. |
| `get_current_table_metrics` | `column_stats`, `table_bloat`, `analytics_function_available` | Both null when the helper is absent **and** when the table has no `pg_stats` rows (never analysed, or analysed while empty; the bloat query needs those rows) — the whole object, not one column's entry. `analytics_function_available` is the helper test, and it alone tells the two cases apart. |
| `get_current_table_metrics` | `extended_stats` | Nested, unlike the windowed rows' flat list of DDL strings: at most one row, whose `ext_stats` is a list of objects, each holding its `CREATE STATISTICS` DDL under its own `ext_stats` key (`extended_stats[0].ext_stats[i].ext_stats`). An empty list means no object when `analytics_function_available` is true, and *not measured* when it is false. |
| `get_top_tables`, `get_table_details`, `get_current_table_metrics` | `bloat_size`, `extra_size` | Both the `datasentinel_analytics` helper's estimate from `reltuples` / `relpages`, never a measurement: `extra_size` is the bytes beyond the estimated minimum page count (it can be negative), `bloat_size` the same gap after `fillfactor` is allowed for, floored at 0. The windowed rows hold the last hourly sample, the live tool the value as of now. |
| `get_postgresql_metrics`, `get_postgresql_stat_io` | `connections_and_wal`, `stat_io` | Flat keys (`connections_p95`, `reads_sum`), not nested dicts. |
| `get_postgresql_metrics` | `instance` percentiles | Computed per database; only `sum` is instance-wide. |
| `get_replication_metrics` | `delay_replay`, `wal_size_replay` | 0 once the standby has caught up, so a non-zero value is real lateness, never an idle-primary artefact. The converse does not hold: both are also 0 on a standby with **no walreceiver** (archive-fed by `restore_command`), where there is nothing to measure. |
| `get_system_metrics` | `swap_in`, `swap_out` | Bytes per minute, not pages. Zero on agentless hosts, along with the detailed memory fields (see the `server` section row above). |
| `get_current_sessions` | `seconds`, query text | `seconds` is the age of the last statement, not of the state: judge an idle session on `state_change` or `xact_start`. The live `analysis_guide` carries the same rule; the two agree. The query text is likewise the **last** statement for any session that is not `active` (idle, idle in transaction, idle in transaction (aborted)): label it *last statement*, never *running*. |
| `get_current_blocking_sessions` | `blocked` | The whole downstream subtree, and a snapshot can hold several independent chains. |
| `get_blocking_scenarios` | most holder and lock fields | Never populated by the historical queries: see `references/analyses/locks.md`. |
| `get_current_execution_plan` | `explain_plan` | `{"plan": "<EXPLAIN text>"}`, not a JSON node tree. |

A zero in any of these is frequently "not collected" rather than "nothing happened": say which one it
is, and never present an empty section as proof of a healthy system.

### Wait-event names — spelling by version, and the two names that are not PostgreSQL's

This is the one home for the rule; every analysis file and both profile translation tables point here and match **case-insensitively**.

- **IO-class names changed case in PostgreSQL 17**, when the names started being generated from `wait_event_names.txt`. PG ≤ 16 reports `WALSync`, `WALWrite`, `WALInitSync`, `WALInitWrite`, `WALRead`, `BufFileRead`, `BufFileWrite`; PG 17+ reports `WalSync`, `WalWrite`, `WalInitSync`, `WalInitWrite`, `WalRead`, `BuffileRead`, `BuffileWrite`. The platform stores the name **exactly as the running major reports it**, and its wait-event catalog carries both spellings as separate keys, so a sum over "`IO:WalSync` + `IO:WalWrite`" written in one spelling **undercounts** on the other. Match on the lower-cased name, and write the spelling the instance's major actually uses in anything shown to the user.
- **`LWLock:WALWrite` is a different event** from `IO:WalWrite` / `IO:WALWrite` on every version: the LWLock is the lock serialising WAL writers, the IO event is the `write()` itself. Both exist on PG 17; the `LWLock` keeps its upper-case spelling. Before PG 13 the LWLock was `WALWriteLock`.
- **`BufferIO` moved type**: `LWLock:BufferIO` on PG 13, `IPC:BufferIO` from 14 (PG 17+ spells it `BufferIo`). **PG ≤ 12 LWLock names differ by more than case**, and case-insensitive matching does not bridge them, so on a ≤ 12 instance every lookup and routing table in this skill is read through this mapping (13+ name ← ≤ 12 name): `LockManager` ← `lock_manager`, `BufferMapping` ← `buffer_mapping`, `BufferContent` ← `buffer_content`, `BufferIO` ← `buffer_io`, `WALInsert` ← `wal_insert`, `WALWrite` ← `WALWriteLock`, `WALBufMapping` ← `WALBufMappingLock`. The tables themselves list the 13+ names only.
- **PostgreSQL 19 renamed the buffer waits.** The wait-event type `BufferPin` is now `Buffer`, and it holds four events instead of one. `Buffer:BufferCleanup` is the former `BufferPin:BufferPin`, the cleanup-lock wait. `Buffer:BufferShared`, `Buffer:BufferShareExclusive` and `Buffer:BufferExclusive` wait for a shared, share-exclusive or exclusive lock on a buffer's content: they replace `LWLock:BufferContent`, which 19 no longer reports. Mapping (19 name ← 13–18 name): `Buffer:BufferCleanup` ← `BufferPin:BufferPin`; `Buffer:BufferShared` + `Buffer:BufferShareExclusive` + `Buffer:BufferExclusive` ← `LWLock:BufferContent`. Case-insensitive matching does not bridge these either, so on a 19 instance every lookup and routing table in this skill is read through this mapping: a row written for `BufferPin:BufferPin` applies to `Buffer:BufferCleanup`, and a row written for `LWLock:BufferContent` applies to the **sum** of the three content-lock events. Shown to the user — a chart bar, a table row, a translated label — the three are **one summed entry** under the content-lock label, unless the question is which lock mode, so one shape never appears as three bars with the same name. **Never read the `Buffer` type as one shape:** on 19 it mixes a VACUUM waiting for a pinned page with hot-page contention between ordinary statements, two findings with different drill-downs. A comparison across an upgrade to 19, or a fleet mixing 19 with older majors, adds the old and the new names, as for the 17 case change; a per-name sum undercounts. The platform's wait-event catalog can return `N/A` for a 19 name in `wait_event_type_description` / `wait_event_description`: read the event from this bullet, and never call it unknown or an `Extension` wait.
- **PostgreSQL 19 also adds events**, read by event like the rest. `IO:CopyFromRead` / `IO:CopyToWrite`: a server-side `COPY` waiting on its own file, pipe or program — the `COPY`'s source or target, never table or index I/O, so it confirms no finding of the I/O analysis; when the source or target is a file on the server, `get_system_metrics` says whether that disk was under pressure (a `COPY FROM STDIN` waits on `Client:ClientRead` instead). `IPC:WaitForWalWrite` / `IPC:WaitForWalFlush` / `IPC:WaitForWalReplay`: a session that ran `WAIT FOR LSN` and waits, by its own request, until WAL is written, flushed or replayed up to a given position — on a standby, a sign of how far it trails, whose lag itself is read in `references/analyses/replication.md`; never a WAL-write fault; `LWLock:WaitLSN` is the shared state behind that command. `Timeout:CommitDelay`: a commit sleeping for `commit_delay` before the WAL flush — a setting the instance chose, not a storage wait; its value is in the collected WAL family of `get_postgresql_metrics`.
- **`CPU:CPU` is the platform's pseudo-event**, not a PostgreSQL wait event: it is what the collector stores for an active backend whose `wait_event IS NULL`. It means the session was *running on CPU*. It describes the session, not the host: a large `CPU` share says the sessions were running on CPU, not that the host was CPU-bound; `get_system_metrics` decides that. There is no `ActivelyRunning` code anywhere in the platform.
- **There is no `WAL` wait-event type.** PostgreSQL's types are `Activity`, `BufferPin` (`Buffer` from 19), `Client`, `Extension`, `IO`, `IPC`, `Lock`, `LWLock`, `Timeout` (plus `InjectionPoint` on 17+), and the platform adds `CPU`. WAL pressure is read by **event**, across three types: `IO:WalWrite` / `IO:WalSync` / `IO:WalInitSync` (the writes and fsyncs), `LWLock:WALWrite` / `LWLock:WALInsert` / `LWLock:WALBufMapping` (contention on the WAL path), and `IPC:SyncRep` (a commit waiting for a synchronous standby — a **replication** signal, `references/analyses/replication.md`). Likewise `LWLock:BufferMapping` and `BufferIO` are an I/O-side story (a page being brought in or evicted), while `LWLock:BufferContent` (on 19 the three `Buffer` content-lock events, see above) is contention on **one hot page already in memory** (a right-most index leaf, a small heavily updated table) whose drill-down is the top statements on the hot table, not a buffer-miss ranking; `BufferPin:BufferPin` (`Buffer:BufferCleanup` on 19) is a **cleanup-lock wait**: VACUUM (or, on a standby, WAL replay) waiting for a page that another session keeps pinned — typically an open cursor, possibly inside an idle-in-transaction session; HOT pruning never waits on it (it takes the cleanup lock conditionally and skips the page), and an idle transaction holds no pin by itself. In the **sampled** data it can only be a manual VACUUM run from a client backend (autovacuum workers and the startup process are excluded at collection), usually an aggressive or `FREEZE` run or an index pass, since an ordinary heap pass skips a pinned page. It is neither I/O nor a heavyweight lock the blocking tools record, and **no tool names the pin holder** (pins are not in `pg_locks`, `pg_cursors` is session-local): the drill-down is `maintenance.md`, not the real-time snapshot — the progress row of the VACUUM that shows the wait, the holder *inferred* from its `get_current_sessions` step, and only while the wait is still running (`references/analyses/workload.md` has the routing row, past windows included); and only `LWLock:LockManager` belongs with heavyweight-lock contention.

### The two parameter sections of `get_postgresql_metrics`

Besides the instance-level aggregates, this tool returns **the parameters that changed during the window** and **the collected `pg_settings` parameter set** — eight category patterns, listed in the *Fields* table above, so a connection, lock-management, client-default or replication parameter is **not in it** and has to be asked for (the changed-parameter diff, by contrast, runs over the whole of `pg_settings`). They are the **spine of `references/analyses/config.md`** — the changed set for its drift mode, the current set for its audit mode — the way the I/O metrics are the ranking axis for `io.md`. This is the tool's least-used output: everywhere else in the skill it is read one family at a time (`wal.md` reads the WAL family, `tables.md` the autovacuum family) or as one delta among several (`compare.md`).

Read the sections' own documentation in `context.sections` before their values. Which fields a changed-parameter entry carries — old value, timestamp, restart-pending state, origin — decides what may be claimed about a change; `config.md` → *Reading the drift set* states the claim allowed at each shape.

**A collected parameter is read, never asked for.** When a finding needs the value of a parameter inside the eight categories — `work_mem`, `hash_mem_multiplier`, `max_parallel_workers_per_gather`, `shared_buffers`, `maintenance_work_mem`, an `autovacuum_*` or `vacuum_cost_*` setting, the checkpoint and WAL family, anything the *Fields* row above lists as readable — and the analysis's batch has not already returned the set for that instance, the value comes from **one `get_postgresql_metrics` call** for the resolved `pg_instance` over the window the analysis confirmed — given in this turn, or inherited from an earlier turn when the request continues that analysis (a drill-down, a next-step menu pick, *"same window as before"*, a `prove`), in which case it is named in the pre-call sentence and never re-asked (`references/time-windows.md` → *A window confirmed earlier in this session — reuse it, name it, don't re-ask*). In a funnel whose batch is fixed and excludes the tool (`workload.md`'s four opening tools), the call is the follow-up the menu offers, never an addition to the batch. For a TECHNICAL-profile user the value is shown as *collected*, with its `source`. For a PLAIN-profile user it is read and used to size the recommendation but never quoted — a GUC name or value from this tool is banned there (`references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement*) — and, where one exists, the developer-owned action carries the result (for a spill, `SET LOCAL work_mem` on the statement's own connection with its target value — a recommendation, which the PLAIN pre-send checklist keeps); otherwise the escalation does (an autovacuum, checkpoint or `shared_buffers` value has no developer-side lever). A parameter **outside** the categories (the *Not collected* list in the same row) is a different case and keeps its existing rule: it is asked for, and the finding is written from the answer, labelled as supplied, never as read (`references/analyses/config.md`). What may be asked **after** a recommendation sized from collected values, as a refinement of it and never as a precondition: a role, session or transaction override on the application's own connections (the collected row is the server-level value the collector's connection sees), how many executions of a statement run at once, or the memory the operator is willing to spend — one criterion for both profiles: **after a recommendation with a value exists, and as a refinement of it**. For a TECHNICAL-profile user the question is stated against the collected value (*"the collected value is 4 MB, source: default; does the reporting role override it on its own connections?"*); for a PLAIN-profile user, who never sees that value, it is stated against the recommendation (*"if your application already sets its own working memory for this report, tell me and I'll re-size"*). An answer is labelled as *supplied*, never as read, and an override replaces the collected value as the basis of the sizing.

❌ **Forbidden:** a question, or a next-step menu line, that asks the user for the value of `work_mem`, `hash_mem_multiplier` or any other collected parameter **at any time**, or for an override, a concurrency figure or a memory budget **before a recommendation with a value exists** — in place of reading the collected values, or as a precondition of the recommendation — *"provide work_mem, hash_mem_multiplier and expected concurrent executions"*, *"what values apply to the connections running this report?"*. Observed in the field: a query drill-down whose captured plan showed a hash spilling to disk closed with exactly that menu line, asked the question again when the line was chosen, and read the values with one call only when the user told it to. Both were in the collected set the whole time. The spill case is spelled out in `references/analyses/query.md` step 4c; `io.md` and `system.md` read the same values from the `get_postgresql_metrics` call already in their batch.

### Cohort filters (`get_workload_summary`)

Unlike the other analytics tools — which require a single-instance `pg_instance` filter — `get_workload_summary` is built to span **many** instances at once:

- Pass an **empty** `filters` list (`[]`) to summarize **every** instance the caller is allowed to see.
- Pass a non-`pg_instance` tag filter to scope to a cohort, e.g. `[{"tag": "application", "value": "crm"}]` (all CRM instances), `[{"tag": "environment", "value": "production"}]` (production only). Any tag exposed by `get_instances` works: `application`, `environment`, `datacenter`, `provider`, `location`.
- Results come back sorted by total active-session samples (busiest instance first), so the dominant instance(s) in the cohort surface immediately.
- Each instance's `wait_events` array is capped at the `top_events` busiest events (default 15); when more exist, the last entry has `wait_event` = `others` and carries only `events_grouped`, `samples`, and `instance_impact_percent` (no percentiles) — treat it as residual load, never as a specific wait.
- Wait-event descriptions are **not** repeated on each entry: look them up in the `metrics.wait_event_catalog` section (`wait_event_types` and `wait_events` maps), returned once per response.

**Sample counts are internal.** Both `get_workload` and `get_workload_summary` express session load as counts of collected samples (`samples` in both, plus `samples_total` in `get_workload_summary`; `get_workload` has no instance total). Use them to rank, sort, and derive shares — but they must **never** appear in user-visible output, because their magnitude reflects the collector's sampling interval and the window length, not how loaded the database was. Report session load as a share percentage, average/peak active sessions, or a ratio instead. Full rule: *Raw sample-count suppression* in `references/communication-style-core.md`.

### Single-table tools — mind the schema parameter name

`get_table_details` and `get_current_table_metrics` both target one table, but the schema argument is named **differently**:

- `get_table_details` → **`schemaname`** (default `"public"`)
- `get_current_table_metrics` → **`schema`** (default `"public"`)

Both take `database` and `relname` as required. `get_table_details` is window-based (historical `pg_stat_*` aggregates); `get_current_table_metrics` is a live agent snapshot (no window, cumulative counters since the last stats reset).

**Neither default resolves a name.** An unqualified table name in a question, a query text or a plan node resolves on the server through the application's `search_path`, which no tool exposes, and both tools match on the schema they are given: the wrong schema returns an **empty** `table` list, not an error, which a reading then mistakes for an unmeasured table. Pass the resolved schema explicitly; the `public` default is never relied on for a name the user or the SQL left unqualified.

**Resolve the schema from what is in hand; ask only when the analysis cannot continue without it.** A schema question is a round trip, so it is asked only when the next call needs a schema and nothing below supplies one. Resolve in this order and stop at the first that applies:

1. **A qualified name in the question or the SQL** (`sales.orders`) settles it for that statement. **A schema the platform returned for that exact relation** settles the call made from it: the `owner` field of a `get_current_progress_operations` row is the schema of the table the operation processes (identified by `relid`), so a drill from that row passes it as is. It is kept for the session only when nothing is kept yet for that table, and it never replaces a schema the user gave.
2. **A schema kept for the session** for that table (*A resolved schema is kept for the session* below).
3. **A `get_top_tables` row in hand**, from this session and the same instance, whose `database` and `rel_name` match, in **exactly one** `schema_name`. Every row carries all three. That schema is used, with no question; whether a single-table call still runs for that table is the analysis file's decision, not this rule's. The result is ranked and limited, so a same-named table in another schema can be missing from it: that is why a schema taken from a row is always written out qualified (`public.orders`): in the pre-call sentence when one is printed, and always in the result, where the user sees it and corrects it.
4. **Rows in two or more schemas** for that `database` and `rel_name`: ask which one the application uses, offering the schemas the rows show.
5. **Nothing in hand**: ask, but only if the analysis needs a call on that table to continue. No call is made only to look for a schema, and nothing is asked about a table the analysis will not drill (a survey that already answered the question, a relation beyond the cap of 5 offered as a follow-up).

❌ **Forbidden:** *"Which schema does the application use for `orders` in `demo`?"* when a `get_top_tables` row in hand shows `orders` in `demo` in the single schema `public`, or when the SQL reads `sales.orders`. The analysis continues with the schema it already has and names it.

**Ask which schema the application uses, not which schemas hold the table.** When the question is needed (cases 4 and 5), it is about the application's `search_path`, so it names the application. Several schemas can hold a table of the same name; a user who answers *"which schemas contain `orders`?"* with two of them has still not said which one the application reads, and the analysis is no further on. One question covers every table of the analysis still unresolved, and names the database:

- **TECHNICAL:** *Which schema does the application use for `customers` and `orders` in `demo`?* With rows in two schemas: *`orders` exists in `demo` in both `public` and `tenant`; which one does the application use?*
- **PLAIN:** *Which schema does your application use for the `customers` and `orders` tables in the `demo` database? If you are not sure, whoever set up the application's database connection can tell you.*

❌ **Forbidden:** *"Table/index health has not yet been checked because the SQL leaves the schemas unqualified: which schemas contain `customers` and `orders` in `demo`?"* Observed in the field. Holding the health check back was right when nothing in hand named the schemas; the question asks for an inventory of the database instead of the one schema the application resolves to.

**A resolved schema is kept for the session.** Once a table's schema is settled, by the user's answer, by a schema the platform returned for the relation (case 1, when nothing is kept yet) or by a single-schema `get_top_tables` row (case 3), it stays that table's schema for the rest of the conversation, keyed by instance, database and table name. Every later analysis that touches the same table (a drill-down, a next-step menu pick, another query that reads it, a live table-metrics check, a report) passes it without asking again, and writes the qualified name (`sales.orders`) in the pre-call sentence when one is printed, and always in the result. It is a statement, not a question: no *"still `sales`?"*. It is re-resolved in these cases only:

- **The user names another schema for the table, in their own words:** *"use tenant.orders"*, *"check tenant.orders bloat"*, *"the other schema"*, *"it's billing, not sales"*. A qualified name the user types in a question counts: the new schema replaces the old one from the next call on, for the rest of the session.
- **A qualified name inside SQL** (pasted, captured, or in a plan) settles that statement only. It is not a change of the kept schema: the next unqualified `orders` still resolves to the kept one.
- **A later `get_top_tables` row shows the same table in a second schema**, and the kept schema came from a row (a survey row or a progress row's `owner`), not from the user: the two schemas are offered as in case 4. A schema the user gave is not reopened by a survey.
- **Another database or instance.** The key differs, so the schema is resolved again from the order above; when that ends in a question, the earlier answer may be offered as the default (*"`sales`, as on `pg-crm-1`?"*), never taken as the answer.

❌ **Forbidden:** *"Which schema does the application use for `orders` in `demo`?"* after the user answered `sales` for that table earlier in the session and then picked a next-step menu line about its bloat. The pre-call sentence names `sales.orders` and the batch fires.

### Output-restricted tools (PLAIN profile)

`get_system_metrics`, `get_postgresql_metrics`, `get_postgresql_stat_io`, and `get_replication_metrics` are **evidence-only for a PLAIN-profile user**: callable in any analysis for any profile, but never the subject of one for that profile, and their output is reported as a verdict rather than a measurement. This restricts **reporting, not calling** — never drop one of these calls from a tool batch because the profile is PLAIN. Parameters and behaviour below are unchanged for both profiles. Full rule: `SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*; wording: `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement*.

### Version-gated tool

`get_postgresql_stat_io` reads `pg_stat_io`, which **only exists in PostgreSQL 16 and later**. Before calling it, check the target instance's major version — the `version` field from `get_instances` (e.g. `"16.0"`). For an instance below 16, don't call it (it returns empty); fall back to `get_postgresql_metrics` for the buffer-cache / write-pressure signals instead. The generic-plan path of `get_current_execution_plan` reads the same field with the same threshold — a `(GENERIC_PLAN) ` prefix needs major version 16 or later, checked before a generic plan is proposed (`references/analyses/plan.md` → *Hard requirement*). Every other analytics tool *runs* on every supported version, but three of their readings are version-gated too, and the *Fields* table above carries each: the `wal_bytes` ranking axis is populated from PG 13 only; `get_current_progress_operations` sees nothing below 12 and grows its coverage through 14; and `get_postgresql_metrics` reports the three `buffers_*` write counters as 0 on 17+.

### `by` values for `get_top_queries`

Default `"total_time"`. One of:
`total_time`, `rows`, `shared_blks_hit`, `shared_blks_read`, `shared_blks_written`, `shared_blks_dirtied`, `temp_blks_read`, `temp_blks_written`, `blk_read_time`, `blk_write_time`, `wal_bytes`.

`wal_bytes` is the ranking axis for the WAL analysis (`references/analyses/wal.md`) the way the I/O metrics are for `io.md`. It is the only way to find the dominant WAL producer: ranked by `total_time`, a statement generating most of an instance's WAL routinely sits near the bottom of the list. It exists from **PostgreSQL 13** (the `pg_stat_statements` WAL columns): below 13 every statement reports 0 and the ranking is meaningless — check `version` first and say "not measured on this version" rather than "no statement generates WAL". `shared_blks_read` counts shared-buffer **misses**, not disk reads: a miss is often served by the kernel page cache, so a `shared_blks_read` ranking finds the statements that work outside `shared_buffers`, and only `blk_read_time` (with `track_io_timing` on — it reads **0**, not absent, when off) or an `IO:DataFileRead` share says how much of that reached storage.

### `by` / `index_by` values for `get_top_tables`

**`by`** (default `"heap_blks_hit"`) — one of:
`heap_blks_hit`, `heap_blks_read`, `idx_blks_hit`, `idx_blks_read`, `idx_scan`, `idx_tup_fetch`, `seq_scan`, `seq_tup_read`, `n_tup_ins`, `n_tup_upd`, `n_tup_del`, `n_tup_hot_upd`, `n_live_tup`, `n_dead_tup`, `n_mod_since_analyze`, `size`.

**`index_by`** (default `"idx_blks_hit"`) — one of:
`idx_blks_hit`, `idx_blks_read`, `idx_scan`, `idx_tup_fetch`, `idx_tup_read`, `size`.

### Time-window rule for `get_top_tables` and `get_table_details`

Table and index metrics are **collected once per hour**, not sampled continuously like the other analytics tools. Each hourly snapshot is registered with the timestamp **`xx:59:59`** (minute 59, second 59) of the hour it covers — i.e. the `14:59:59` sample holds all table/index activity for the `14:00–15:00` hour.

Because of this, the requested window must **span the `xx:59:59` mark of every hour you care about**, or the call returns no rows:

- A window that falls entirely between two hourly marks (e.g. `14:05–14:40`) misses the `14:59:59` sample → empty result.
- Before calling, widen the window so it includes the `xx:59:59` timestamp(s) of the target hour(s) — e.g. extend `14:05–14:40` to at least `14:00–14:59:59` (or the surrounding hour boundary).
- This affects **both hourly-sampled table tools**: `get_table_details` runs the same `pg_stat_tables` query over the caller's window with no widening, so a window that misses the mark returns an empty `table` list there too. Don't change the window used for any other tool in the same analysis.

If `get_top_tables` or `get_table_details` comes back empty while the other tools have data, suspect a too-narrow window first — confirm it covered an `xx:59:59` mark before concluding there was no table activity.

### Real-time relation routing

When a real-time workflow needs relation metrics, use this deterministic order:

1. Known relation names and `real_time_access = true` → use `get_current_table_metrics` for each relation; no time window.
2. `real_time_access = false` → use `get_top_tables` over the previous completed **local** hour with `utc_time = false`.
3. Unknown relation names / broad survey → use `get_top_tables` over the previous completed local hour even when real-time access exists, because the live tool requires a relation name. Optionally inspect the discovered relations live afterward.

Previous-hour calculation: `to_time = start of current local hour - 1 second`; `from_time = start of that previous hour`.

At 14:35, use 13:00:00–13:59:59. Never use 14:00:00–14:59:59 before its 14:59:59 sample exists, and never describe previous-hour metrics as current.

---

## Report tools

Constraints that apply to every report tool:

- Monitored instance name is required in `filters` (e.g. `[{"tag": "pg_instance", "value": "mydb:5432"}]`). Never leave `filters` empty — always ask.
- **The `pg_instance` value must come from `get_instances`, not from the user's message.** A name the user typed is resolved against `metrics.instances` and confirmed before the report call — a report is the one request where a typo or an unmonitored instance is not caught by anything downstream. Rule and matching steps: `SKILL.md` → *Choose an instance* → *A typed name is a search key, not a resolved instance*.
- Time window ≤ 24 hours. Reject longer ranges and ask to narrow.
- Default `utc_time = false` (local time). Only set `true` if the user explicitly provides UTC. Never ask.

### Shared required parameters

| Parameter | Required | Notes |
|---|---|---|
| `from_time` | yes | Start of window |
| `to_time` | yes | ≤ 24h of `from_time` |
| `filters` | yes | At least `{"tag": "pg_instance", "value": "<instance_name>"}` |
| `utc_time` | no | Default `false` (local time). Set to `true` only if the user explicitly provides UTC. Never ask. |

Common filter tags: `pg_instance`, `host`, `environment`.

### Per-tool reference

| Tool | Description | Extra parameters |
|---|---|---|
| `generate_full_report` | Comprehensive: instances + queries + server + workload | `limit` (default 20, min 10) |
| `generate_workload_report` | Session history (Average Active Sessions) overview | — |
| `generate_top_queries_report` | Top SQL by a chosen metric | `by` (default `"total_time"`), `limit` (default 20, min 10) |
| `generate_query_report` | Deep-dive on a single SQL query | `query_md5_id` *(required)* |

### Filters format

Translate natural language into filter arrays:

- *"for instance mydb:5432"* → `[{"tag": "pg_instance", "value": "mydb:5432"}]`
- *"for all instances on host prod-server"* → `[{"tag": "host", "value": "prod-server"}]`
- *"all instances"* → `[]`

### Report output

The PDF is produced server-side by the Datasentinel platform, not by the assistant. The `generate_*_report` tools ask the platform to build the report and return a download URL — the assistant doesn't render, compile, or author any part of the PDF. Make this clear when presenting: *"Datasentinel has generated your report. Here is the download link:"*. Never describe the PDF as something you created.

The response is `{"download_url": "<url>"}`. Display the URL as a clickable link and always include this note:

> **Download link — available for 7 days.** Open it in your browser. It can be opened several times; the report is deleted 7 days after it was generated. Anyone who has the link can download the report during those 7 days, so share it only with people allowed to see it.

Never attempt to download the PDF yourself (no `curl`, `wget`, etc.) and never try to open, parse, or summarise its contents. Your role ends at presenting the link.

---

## Tool response structure (analytics tools)

Every analytics tool (everything except `check_token_and_user`, `get_platform_status`, and the `generate_*_report` family) returns:

```json
{
  "context": {
    "sections": { "<section_key>": "<description>" },
    "analysis_guide": "<LLM-facing prompt with interpretation rules>"
  },
  "metrics": { ... }
}
```

- **`context.sections`** — a dictionary keyed by section name, each value a plain-English description of what that section represents, how it was sampled, and what every field means. This is the authoritative schema for the data in `metrics` — read it before interpreting anything.
- **`context.analysis_guide`** — a structured prompt from Datasentinel with interpretation rules for that tool. Follow it as the primary framework when summarising or recommending; it takes precedence over generic heuristics.

In order: read `sections` for shape and semantics, read `analysis_guide` for rules, then read and interpret `metrics`. These fields exist to keep analysis accurate and consistent — don't skip them.

**`context.truncation` — the response was cut to fit.** When a response would exceed the MCP transport size limit (~1 MB), the server trims trailing items from its largest metrics arrays and reports it here: `{"truncated": true, "sections": {"<section>": {"original_items": N, "kept_items": K}}, "note": "..."}`. Arrays are sorted most-significant-first, so what remains is the most important part, and server-computed totals and shares (impact percentages, `samples_total`) still reflect the **full** data. When this key is present: state in the response that the listed sections were truncated (kept K of N), never present a trimmed list as complete, and to recover the rest narrow the time window, tighten `filters` to a single instance, or switch to a summary tool. Absent key = complete response; don't mention it.

**`get_instances` is a partial case.** It returns the same envelope, `analysis_guide` included, but its rows are an inventory, not metrics: read `context.sections.instances` for the field meanings and its guide for the reading rules, then read `metrics.instances` — the three-step order holds, there is just no analysis to build on it. The five live tools (`get_current_*`) all ship a guide too; `get_current_execution_plan`'s is the one to read before interpreting a live plan.

---

## Error handling

> **`SKILL.md` → *Error handling* is authoritative for what to do about a failure.** It owns the shared buckets — 401 / expired token (including the environment split: delete the cache file in CLI, drop the token from memory elsewhere), 422 validation errors, 500, the missing-tool ladder, the no-HTTP-fallback rule, and the no-automatic-retries rule. Don't act on a copy of those rules from here, and don't restate them here: an out-of-date duplicate is how a non-CLI session ends up trying to delete a token file that doesn't exist.

This section covers only what is **specific to these tools** — the error envelope, and the failure modes `SKILL.md` doesn't enumerate.

**The envelope.** Every failure surfaces the same way: as a **tool error** (an `isError` result) carrying a short, human-readable message — never as a normal result with an error buried in its body. There is no `{"error": ...}` payload to inspect: if a call errors, read the message and act on it.

**Tool-specific failure modes:**

- **MCP add-on not enabled** (from `check_token_and_user`, or from any other tool — `get_platform_status` included) → the licence does not include the MCP option. Stop the flow: relay the server's message, don't retry, don't call any analytics/report tool. Only the commands that make no tool call (`help`, `version`, `platforms`) stay available. Full rule in `SKILL.md` (Step 2a, *MCP add-on gate*).
- **No live route for the instance** (real-time `get_current_*` tools) → the named instance has no reachable agent; the message says so. Re-check the instance name (`server@instance`), confirm the agent is connected, and that `real_time_access` is true before retrying.
- **Report generation failed / unexpected response** (`generate_*_report`) → relay the message; don't fabricate a download link.
- **PostgreSQL version gate** (`get_postgresql_stat_io`) → `pg_stat_io` doesn't exist below PostgreSQL 16; check `version` from `get_instances` before calling rather than reading the error after.
