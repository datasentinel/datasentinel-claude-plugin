# I/O analysis

Drill-down to determine whether an instance is **I/O-bound** — spending its time waiting on disk reads or writes — and to pinpoint *which queries, which tables/indexes, and which part of the storage stack* are responsible. *"Is the database disk-bound?"*, *"why is I/O so high?"*, *"what's hammering the disks between 14:00 and 15:00?"*, *"drill into the I/O wait I saw in the workload analysis."*

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user asks whether the instance is **I/O-bound / disk-bound**, or about disk reads, writes, throughput, or latency.
- A `workload.md` analysis classified the window as **I/O-bound** — `IO`-class events dominant: `DataFileRead` / `DataFileWrite` / `DataFileExtend` / `DataFileSync`, the temp-file pair `BufFileRead` / `BufFileWrite` (spelled `BuffileRead` / `BuffileWrite` on PostgreSQL 17+), or the WAL writes and fsyncs — and the user wants to drill into it. This is the most common entry point — when you arrive this way you already have the `get_workload` result; reuse it and skip the gate in step 3.
- The user reports slow storage, high `iowait`, or storage saturation alarms.

If the user is asking about CPU, locks/blocking, or a general "what happened" with no I/O angle, use `workload.md` instead. This file is the focused I/O funnel.

## The funnel (the spine of this analysis)

Six tools, in a deliberate order: **confirm → attribute → quantify → corroborate.**

1. **`get_workload`** — *confirm*. Is the instance actually waiting on I/O, and is it **reads, writes, file extension, temp spill, or WAL**? This is the gate; if I/O isn't a dominant wait, stop here. The gate is the **whole `IO` wait-event type plus the buffer-pool coordination events** (`IPC:BufferIO`, `LWLock:BufferMapping`), not the four read/write names alone — except the PostgreSQL 19 `COPY` events `IO:CopyFromRead` / `IO:CopyToWrite`, which are not part of the gate (`references/tools.md` → *Wait-event names — spelling by version*). `BufferPin:BufferPin` (`Buffer:BufferCleanup` on 19) is **not** one of them: it is a cleanup-lock wait — VACUUM (or WAL replay on a standby) waiting for a page another session keeps pinned, typically an open cursor; HOT pruning never waits on it, and in sampled data it is a manual VACUUM, since autovacuum is excluded at collection — and it routes to `maintenance.md`, not here and not to the real-time snapshot: the VACUUM's live progress row, with the holder *inferred* from its `get_current_sessions` step while the wait is still running (the routing row, past windows included, is in `workload.md`; no tool names a pin holder, and `get_blocking_scenarios` cannot see it) — see the table in *How to read I/O*.
2. **`get_top_queries` by an I/O metric** — *attribute (logical)*. Which SQL is driving the block reads/writes.
3. **`get_top_tables` by an I/O metric** — *attribute (physical)*. Which tables and indexes are hot for disk I/O.
4. **`get_postgresql_metrics`** — *quantify (instance)*. Buffer cache hit ratio, checkpoint / bgwriter write pressure, temp-file spill.
5. **`get_postgresql_stat_io`** — *quantify (fine-grained)*. Reads vs hits, **writes**, writebacks, extends, evictions, reuses, fsyncs broken down by `backend_type` / `object` / `context` — *who* is doing the I/O and *why*. `writes` is the write counter; `writebacks` only counts flush *requests* handed to the kernel; `fsyncs` is populated in context `normal` alone. **PostgreSQL ≥ 16 only** (see *Version gate* below); on older instances this step drops out and steps 4 + 6 carry the load. Rows with `object = wal` appear on **PostgreSQL 18+** only, and on 18 the tool keeps `op_bytes` as one cumulative byte counter rather than the catalog's three byte columns (`references/tools.md` → *Fields that are not what their name suggests*).
6. **`get_system_metrics`** — *corroborate (host)*. Disk throughput, latency, and `iowait` — is the storage layer actually saturated, or just busy while served from cache?

### Version gate — `get_postgresql_stat_io` needs PostgreSQL ≥ 16

`pg_stat_io` only exists in PostgreSQL 16 and later, so **step 5 applies only to instances on PG 16+**. Determine the major version from the `version` field returned by `get_instances` (e.g. `"16.0"` → 16): in hand when the instance came from an inventory row; an instance resolved from a result row (a fleet drill-down) has no row, so read it with the one silent field lookup `SKILL.md` → *Choose an instance*, step 1 allows — no question, no overview. For an instance **below 16**, drop step 5 from the funnel — the fine-grained backend/object/context breakdown simply isn't collected — and lean harder on `get_postgresql_metrics` (step 4: cache hit ratio, bgwriter/checkpoint write pressure) and `get_system_metrics` (step 6: host disk) to carry the quantify-and-corroborate part. Don't apologise for the missing breakdown; just omit the *I/O breakdown* section from the output.

## How to read I/O (read before interpreting)

- **Reads vs writes vs extension vs temp vs WAL — decide it from `get_workload` first**, because it picks the ranking metrics for steps 2–3. **Spelling:** the IO-class names are stored exactly as the instance's major reports them — `BufFileRead` / `WALWrite` / `WALSync` on PG ≤ 16, `BuffileRead` / `WalWrite` / `WalSync` on 17+ — so match the rows below **case-insensitively** and write the instance's spelling in the output; `LWLock:WALWrite` is a *different* event (the lock, not the write) and keeps its upper case on every version. The rule and the full list: `references/tools.md` → *Wait-event names — spelling by version*.

  | Dominant I/O wait in `get_workload` | What it means | `get_top_queries` `by` | `get_top_tables` `by` / `index_by` |
  |---|---|---|---|
  | `IO:DataFileRead` | a buffer miss (shared, or a temporary table's local buffers) being filled from the OS — page cache or disk | `shared_blks_read` (or `blk_read_time`) | `heap_blks_read` / `idx_blks_read` |
  | `IO:DataFileWrite`, `IO:DataFileSync` / `DataFileFlush`, checkpoint/bgwriter writes | dirty-buffer writeback and its fsync | `shared_blks_written` (or `blk_write_time`) | `heap_blks_read` / `idx_blks_read` (+ read the DML counters `n_tup_*`) |
  | `IO:DataFileExtend` | relations growing — new pages being allocated under concurrent inserts | `shared_blks_dirtied` or `rows` on `INSERT` / `COPY` statements | `n_tup_ins`, `size` |
  | `IO:BufFileRead` / `BufFileWrite` (`BuffileRead` / `BuffileWrite` on 17+) | **temp-file spill** — sorts or hashes that outgrew their memory budget | `temp_blks_read` / `temp_blks_written` | `heap_blks_read` / `idx_blks_read` |
  | `IO:WALWrite` / `WALSync` / `WALInitSync` (`WalWrite` / `WalSync` / `WalInitSync` on 17+), `LWLock:WALWrite` | WAL / commit write pressure | `wal_bytes` (PG 13+) | tables less relevant — lean on steps 4–5, then `wal.md` |
  | `IPC:BufferIO` (`LWLock:BufferIO` on 13, `buffer_io` on ≤ 12, `BufferIo` on 17+), `LWLock:BufferMapping` | another backend is already reading or evicting the page this one needs — buffer-pool coordination under read pressure (`BufferPin` — `BufferCleanup` on 19 — is not this: see the gate) | `shared_blks_read` | `heap_blks_read` / `idx_blks_read` |

  A window dominated by any row above passes the gate; the first table-and-query names alone (`DataFileRead` / `DataFileWrite` / `BufFile*`) are the common cases, not the whole class, and a `DataFileExtend`-dominated bulk-load window is as I/O-bound as a read-bound one.

  Tables have no write-block ranking axis (writes go through shared buffers and the bgwriter/checkpointer), so `heap_blks_read` / `idx_blks_read` are the table-level I/O axes — and they count **buffer misses**, like `shared_blks_read` below, not disk reads. For write-heavy windows the *write* story is carried by `get_postgresql_metrics` (bgwriter, checkpoints) and `get_postgresql_stat_io` (writes, writebacks, extends, fsyncs).

- **`blk_read_time` / `blk_write_time` are zero unless `track_io_timing` is on.** They read **0**, never absent, when it is off — so a `by = "blk_read_time"` ranking on such an instance returns a list ordered by nothing. Check `track_io_timing` in the collected parameter set (`get_postgresql_metrics`; the `Statistics%` category is collected) before choosing a timing axis, and fall back to the block counts when it is off. Turning it on needs only a reload; how to recommend it, the clock-overhead check included, is in `references/analyses/config.md` → *The observability row is worth its place*.

- **Cache hit ratio is the headline efficiency number — for PostgreSQL's own buffers, not for the disk.** From `get_postgresql_metrics` INSTANCE: `blks_hit / (blks_hit + blks_read)`. `blks_hit` counts hits in **PostgreSQL's own buffers**: `shared_buffers`, plus the backend-local buffers (`temp_buffers`) that serve temporary tables. The kernel page cache is invisible to it, so a low ratio says *the working set doesn't fit in PostgreSQL's buffers* and nothing more — the misses may be served from memory by the OS at microsecond cost, or from disk. On PostgreSQL 16+, check the `object = temp relation` rows of `get_postgresql_stat_io` before calling it a `shared_buffers` finding: when temporary tables carry a material share of the relation-object `reads_sum`, the lever is the application's temp-table use or a per-session `temp_buffers`, not `shared_buffers`. Below 16 no tool here returns that split (the statement tools carry `shared_blks_*` and `temp_blks_*` only), so say "PostgreSQL's buffers" rather than naming `shared_buffers`. Pair it with `get_postgresql_stat_io` `reads_sum` vs `hits_sum` per `(backend_type, context)` to localize *where* the misses happen (`client backend / normal` = query reads, `autovacuum worker / vacuum` = maintenance, `* / bulkread` = large sequential scans — `COPY` loads are `bulkwrite`, not `bulkread`), and with the host to find out whether they reached storage at all. The "~99 % for OLTP" target quoted in the worked examples is a community rule of thumb, not a platform threshold: say so when quoting it, and let the per-tool `analysis_guide` override it.
- **A buffer miss is not a disk read.** `shared_blks_read` (per query), `heap_blks_read` / `idx_blks_read` (per table), `blks_read` (per instance) and `pg_stat_io.reads` all count **buffer misses** (in shared buffers, or in the local buffers of a temporary table; only the per-query `shared_blks_read` excludes temporary tables — and for `pg_stat_io` only the `object = relation` / `temp relation` rows: the `object = wal` rows on 18+ count WAL segment reads, not buffer misses) — blocks PostgreSQL asked the operating system for; `shared_blks_hit + shared_blks_read` is the logical total. A miss is often an OS-page-cache hit, so a query can top `shared_blks_read` while the disk is idle. Call a window disk-bound only when the host agrees (`get_system_metrics` `read_time` / `write_time`, `os_iowait`); `blk_read_time` (with `track_io_timing` on) names the queries that spent the time. An `IO:DataFileRead` share in the wait split is not that signal: the wait brackets the read syscall whether the kernel served the page from its cache or from disk, so it says reads took time, not where the blocks came from. High `os_iowait` + high disk latency = saturated storage; low `iowait` despite heavy buffer misses = served from the page cache (the fix is query/index work, or `shared_buffers`, not faster disks). Write *"buffer misses"* or *"blocks fetched outside shared buffers"*, never *"disk reads"*, until that corroboration is in hand — the server's own section text calls these columns "disk reads", and this file deliberately does not follow it on that one word.
- **Temp spill** shows up as `BufFileRead` / `BufFileWrite` waits (`Buffile*` on 17+), `temp_files` / `temp_bytes` in `get_postgresql_metrics`, and `temp_blks_read` / `temp_blks_written` on the statements. It does **not** show up in `get_postgresql_stat_io`: `object = temp relation` there means **temporary tables** (`CREATE TEMP TABLE`, backend-local relations, which is how the tool's own guide reads it), and the `BufFile` spill files that sorts and hashes write are not tracked by `pg_stat_io` at all. The lever is the query (sort or hash less) or its memory budget, not the storage — and the budget is **per operation**, not per statement: every sort and hash node in a plan gets its own `work_mem`, and hash operations get `work_mem × hash_mem_multiplier` (2.0 by default since PG 15). Scope a raise to the statement (`SET LOCAL work_mem` in its transaction) or to a role or database; never recommend raising the global default from a spill finding, because a plan with many nodes under high concurrency multiplies it.
- **Write pressure — read who is writing.** `get_postgresql_stat_io` `writes` / `writebacks` / `extends` / `fsyncs` by `backend_type`, and `get_postgresql_metrics` BACKGROUND `buffers_checkpoint` / `buffers_backend` / `checkpoints_req` vs `checkpoints_timed`. The healthy shape is writes and fsyncs concentrated in the **checkpointer** and background writer — that is their job. The misconfiguration signal is the inverse: a large share of `writes` or any `fsyncs` by **`client backend`** means backends are evicting dirty pages themselves because the background writer and checkpointer cannot keep up (`shared_buffers` too small for the dirty working set, `bgwriter_*` too timid, or checkpoints too far apart for the write rate) — that is the pointer to checkpoint / bgwriter tuning; a bulk load's `bulkwrite` context writing its own pages is normal and excluded. **On PostgreSQL 17+** `buffers_backend` and `buffers_backend_fsync` in `get_postgresql_metrics` are **always 0 by construction** (PostgreSQL removed them), and `buffers_checkpoint` is populated only by an agent from October 2026 on (from `pg_stat_checkpointer.buffers_written`), so the backend-write signal there is the `client backend` row of `get_postgresql_stat_io` alone; never read the 0 as "no backend writes" (`references/tools.md` → *Fields that are not what their name suggests*).
- **The per-tool `analysis_guide` wins** over the heuristics above when they conflict — `SKILL.md` → *Interpreting analytics responses*.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known.

2. **Clarify the time window.** The standard rule — `SKILL.md` → *Step 3 — Choose an instance*, *Time window check* — applies unchanged.

   **No tool call until the window is confirmed** — given now, or inherited from this session's last confirmed window when the request continues that analysis, which counts as confirmed and is not re-asked (`SKILL.md` → *Time window check*).

3. **Gate — fire `get_workload` first, on its own.** Confirm I/O is a dominant wait — the whole `IO` type plus the buffer-coordination events, both spellings — and read the read/write/extend/temp/WAL split from the specific events (see the table above).
   - **I/O waits are minor / not dominant** → stop. Tell the user the window isn't I/O-bound, name the shape that *does* dominate, and offer the general `workload.md` path. Don't run steps 4–6 just because they were asked for — the funnel only makes sense once I/O is confirmed.
   - **Arriving from a workload analysis already in this session** that classified the window I/O-bound → reuse that `get_workload` result, don't re-fetch.

4. **Choose the ranking metrics** for `get_top_queries` (`by`) and `get_top_tables` (`by` / `index_by`) from the read/write split, using the table in *How to read I/O*. A timing axis (`blk_read_time` / `blk_write_time`) only when `track_io_timing` is on for the instance; `wal_bytes` only on PG 13+. State the choice in one short sentence (it's a choice the user can't infer — see the *narrow exception* in `SKILL.md`).

5. **Fire the drill-down batch in parallel** — one batch (within the parallel cap of 5), same window as the gate:

   `get_top_queries` (by the chosen I/O metric) · `get_top_tables` (by the chosen I/O metric + `index_by`) · `get_postgresql_metrics` · `get_postgresql_stat_io` · `get_system_metrics`.

   **Widen only the `get_top_tables` window to cover the `xx:59:59` hourly mark** — its table/index metrics are collected once per hour and stamped at `xx:59:59`, so a narrow gate window can return no rows even when the others have data. Keep every other tool on the gate window. See the *Time-window rule for `get_top_tables` and `get_table_details`* in `references/tools.md`.

   **Check the instance version first (see *Version gate* above).** Include `get_postgresql_stat_io` **only when the instance is PostgreSQL 16+** (`version` from `get_instances`). On an older instance, drop it — the batch is then four tools and the *I/O breakdown* output section is omitted.

   **The batch is identical for both profiles — including PLAIN.** Three of these five calls (`get_postgresql_metrics`, `get_postgresql_stat_io`, `get_system_metrics`) are the infrastructure tools restricted for PLAIN output (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*). That restriction governs **what is reported, never what is called**. Never trim this batch because the profile is PLAIN: the verdict that funnel exists to produce — *"the storage kept up; the queries are where the time went"* versus *"the storage couldn't keep up"* — comes from exactly those three calls, and it is the most actionable sentence a developer gets out of this analysis. A PLAIN-profile run therefore looks, from the tool log, like an analysis whose evidence is mostly invisible in the output. That is the intended shape.

   One consequence: the PG-16 version gate is **invisible to a PLAIN-profile user** either way, since the *I/O breakdown* section is suppressed for that profile at any version. Don't surface a version caveat to them.

   Read each response's `context` (sections, then analysis_guide) before its `metrics` — the reading gate applies per call (see `SKILL.md`).

6. **If the batch is empty** (queries/tables return nothing despite I/O waits in the gate), the I/O was likely background/maintenance (autovacuum, checkpoint, replication) rather than user queries — say so and lean on `get_postgresql_stat_io` (which `backend_type` dominates) and `get_postgresql_metrics` (checkpoint/bgwriter) to explain it. Two other causes before "background": the ranking axis may be one the instance does not populate (`blk_read_time` with `track_io_timing` off, `wal_bytes` below PG 13 — both read 0 on every row), and the platform records a statement only past 2 calls or 1 s per cycle and below the daily statement limit (`references/tools.md`, the `get_top_queries` row).

7. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**, prose on the next line. Omit any section with nothing meaningful.

   ```markdown
   ## I/O analysis — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### I/O verdict
   Is it I/O-bound? Share of session time on I/O waits, and the read / write / extend / temp / WAL split. The one-line answer — and whether the misses reached storage or stopped at the page cache, which only the host section can say.

   ### Where the I/O comes from (queries)
   Top queries by the chosen I/O metric, SQL snippet per the identifier-suppression rule. Label the block columns as buffer misses, not disk reads, unless the host section has confirmed storage pressure.

   ### Hot objects (tables & indexes)
   Top tables and indexes by buffer misses (`heap_blks_read` / `idx_blks_read`); call out seq-scan-driven misses vs index misses.

   ### Cache & write pressure
   Buffer cache hit ratio (a figure for PostgreSQL's own buffers, not for the disk — name `shared_buffers` only after the 16+ temp-relation check in *How to read I/O*, never below 16); checkpoint / bgwriter write pressure, with the client-backend write share as the tuning signal; temp spill — from `get_postgresql_metrics`.

   ### I/O breakdown  *(PostgreSQL 16+ only — omit on older instances)*
   `pg_stat_io` by backend_type / object / context — reads vs hits, writes, writebacks, extends, fsyncs, who's doing it and why. `object = wal` rows only on 18+.

   ### Host storage
   Disk throughput, latency, and iowait — saturated vs just busy. The line that decides "faster disks" vs "fix the queries". Volumes and rates scaled (`88.3 GB written`, `240 MB/s`), never the raw byte count the tool returns (`SKILL.md` → *The units pass*).
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — this analysis stays open to them, with less in it.** The scaffold above is the TECHNICAL rendering; for a PLAIN-profile user it collapses into numbered findings sections exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes. What is specific to this file is **which evidence reaches those sections**:

   | Scaffold section's evidence | Built from | Reaches a PLAIN-profile user as |
   |---|---|---|
   | `### Key points` | mixed | ✅ the same card block — infrastructure cards carry verdicts as values, not numbers |
   | `### I/O verdict` | `get_workload` | ✅ a row, in full |
   | `### Where the I/O comes from (queries)` | `get_top_queries` | ✅ rows **with their numbers** — this is what they act on, and it keeps its per-query detail table |
   | `### Hot objects (tables & indexes)` | `get_top_tables` | ✅ rows **with their numbers**, detail table kept |
   | `### Cache & write pressure` | `get_postgresql_metrics` | 🛑 one **ladder 3** verdict in a row |
   | `### I/O breakdown` | `get_postgresql_stat_io` | 🛑 **nothing** — no developer-facing version of a backend_type/context breakdown exists |
   | `### Host storage` | `get_system_metrics` | 🛑 one **ladder 3** verdict in a row — never dropped: this is the *"is this mine to fix?"* answer |

   Ladders and the exact wording: `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement*.

   **Jargon translations — audit each term by its source tool, not by how it sounds.** The provenance rule in the profile file governs; applied to this analysis:

   - ✅ `DataFileRead` → *"reading table data that wasn't in the database's memory"* (a wait event from `get_workload`) — keep; say *"from disk"* only once the host verdict has confirmed storage pressure, because the wait fires on page-cache hits too.
   - ✅ `shared_blks_read` → *"data blocks fetched outside the database's own cache"* (per **query**, from `get_top_queries`) — keep, **with its value**; same caveat on *"from disk"*.
   - ⚠️ `blk_read_time` → *"time spent waiting for disk reads"* — **provenance-dependent**. Per query (`get_query_details`): keep with its value. For the instance (`get_postgresql_metrics`): verdict only.
   - 🛑 *cache hit ratio* → ~~*"share of data served from memory"*~~ — instance-level, from `get_postgresql_metrics`. No translation makes this reportable; use the ladder rung instead.
   - 🛑 `iowait` → ~~*"time the server waited on storage"*~~ — host-level, from `get_system_metrics`. Same: ladder rung, not a translation.

   The trap is that the last two read as perfectly good plain English. They are still measurements, and a plain-English measurement is exactly what this restriction exists to prevent. TECHNICAL keeps every raw term and every number.

8. **Offer next steps** — 2–4 concrete options tied to what the funnel showed:
   - Drill into the worst I/O query's captured plan (`get_query_details` — `references/analyses/query.md`) to see whether a missing index turns a seq scan into an index scan.
   - If temp spill dominates → suggest reviewing what the offending queries sort or hash, and a `work_mem` scoped to those statements or their role (`SET LOCAL`; hashes get `work_mem × hash_mem_multiplier`) — never a global raise from this finding. The `work_mem`, `hash_mem_multiplier` and `max_parallel_workers_per_gather` the sizing needs are in the batch's own `get_postgresql_metrics` result (step 5's batch): read them there, never ask the user for them (`references/tools.md` → *The two parameter sections*).
   - If write/checkpoint pressure dominates — client backends doing the writes or fsyncs — → suggest reviewing checkpoint / bgwriter settings, or hand off to `wal.md` when the WAL events carry the write share.
   - Widen or shift the window. Both standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*).

## Charts

Charts sit in block 3 of the Response stack (after the Key points widget, before the textual summary — see `SKILL.md`). **Don't emit a chart `show_widget` call before the Key points widget.** For the I/O drill-down, convey the following — **pick the most relevant chart type for each** (see *When and how* in `references/visualization.md`; don't default to one type):

- Top wait events by total session load, with the I/O category highlighted (from `get_workload`).
- Top queries by the chosen I/O metric, truncated SQL as labels (from `get_top_queries`).
- Top tables by buffer misses — `heap_blks_read` (from `get_top_tables`); label the axis as misses, not disk reads.
- Host disk read/write throughput and `iowait` over the window (from `get_system_metrics`).

Cap at 4 charts per response; offer the rest as follow-ups.

## Full response stack — worked example (TECHNICAL, charts on)

The instance in this example runs **PostgreSQL 16**, so its IO-class events carry the pre-17 spelling (`BufFileRead`, `WALSync`) — only `DataFileRead`, unchanged across versions, appears below. The host section confirmed storage saturation, which is what licenses the words "disk reads" in the cards.

```
1. ## I/O analysis — pg-crm-3330@:9342, 14:00–15:00 local

2. show_widget call — Key points metric cards (single call, 5 cards):
     "I/O share — 68% of session time — DataFileRead dominant"
     "Top I/O query — SELECT … FROM orders — 1.2M buffer misses, confirmed disk reads"
     "Hot table — orders — 70% of heap buffer misses, seq-scan driven"
     "Cache hit ratio — 91% — below the ~99% OLTP rule of thumb"
     "Host disk — 240 MB/s read, iowait 35% — storage saturated"
   ↑ Block 2. First widget call. MUST precede any chart.

3. show_widget — Bar: top wait events (IO highlighted)
4. show_widget — Horizontal bar: top queries by shared_blks_read (axis: buffer misses)
5. show_widget — Horizontal bar: top tables by heap_blks_read (axis: buffer misses)
6. show_widget — Line: host disk throughput + iowait
   ↑ Block 3. Up to 4 charts.

7. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

8. ### I/O verdict
   The window was read-bound — 68% of session time on DataFileRead, negligible writes —
   and the misses reached storage: iowait 35% with elevated read latency on the host.

9. ### Where the I/O comes from (queries)
   Table (Query, Buffer misses, Read time, Notes) — read time is populated because
   track_io_timing is on for this instance; with it off the column reads 0 and is dropped.

10. ### Hot objects (tables & indexes)
    orders drives 70% of heap buffer misses via sequential scans; no index on status.

11. ### Cache & write pressure
    Hit ratio 91% — working set exceeds shared_buffers (temp relation rows negligible, see the breakdown; says nothing about the page cache
    on its own; the host section does); no temp spill; writes and fsyncs all in the
    checkpointer, none by client backends — the write path is healthy.

12. ### I/O breakdown
    client backend / relation / normal = 80% of reads; temp relation negligible; autovacuum minor.

13. ### Host storage
    iowait 35%, read latency elevated — storage is the bottleneck, not just busy.

14. **What would you like to do next?**
```

The stack above is the **TECHNICAL** rendering.

### The same window, PLAIN profile — charts on

Same five tool calls, same window, same evidence. Only the reporting changes.

```
1. ## Why the queries were slow — pg-sales-3740, 04:20–05:00 local

2. ### Key points
   | Metric        | Value                                                     |
   |---------------|-----------------------------------------------------------|
   | Storage       | couldn't keep up with what was being asked of it          |
   | Worst query   | the orders lookup — 70% of the disk reads in this window  |
   ↑ Verdict as a value for the infrastructure card. No iowait %, no hit ratio.
     "Disk reads" is licensed here by the storage verdict in the row above it; on a
     window where the storage kept up, the same card says "data fetched outside the
     database's cache".

3. show_widget — Horizontal bar: top queries by data fetched outside the cache  (from get_top_queries — allowed)
   show_widget — Horizontal bar: top tables by data fetched outside the cache   (from get_top_tables — allowed)
   ↑ Two charts, not four. The host-disk line and any pg_stat_io chart are dropped —
     see the pre-chart checklist in `SKILL.md`, item 3.

4. ### 1 — Full table read on `orders`
   One lookup on `orders` reads the whole table on every call — 2.4 million data blocks fetched from disk in this window (the storage was saturated, so these were real disk reads, not cache fetches).

   | Why it matters | What to do |
   |---|---|
   | It is 70% of all the disk reading the database did, and everything else queued behind it. | Add an index on the column it filters (`status`) so it stops reading every row. |

   > ### Expected gain
   > Should remove most of that **70%**, and per-call time drops **from seconds to milliseconds**.

   ---

   ### 2 — Storage couldn't keep up
   The storage couldn't keep up with what was being asked of it.

   | Why it matters | What to do |
   |---|---|
   | Every query touching disk waited longer than it should have — including ones that look healthy. | Fixing 1 removes most of the load. If it persists afterwards, raise the storage with whoever operates the database server. |

   > ### Expected gain
   > Recovers the delay affecting **every query in the window**, not just the slow one.

   ---
   ↑ Query- and table-level numbers kept in full. The storage finding is a verdict.
     No `### What we found` wrapper — the numbered sections are the findings block.

5. **What would you like to do next?**
```

Note what survived and what didn't. The query in row 1 keeps `2.4 million data blocks` because it came from `get_top_queries` and the developer owns that query. The storage finding in row 2 has no `iowait 35%`, no `read latency`, no hit ratio — and it still carries the whole diagnosis. Sections *Cache & write pressure* and *Host storage* collapsed into that one row; *I/O breakdown* is gone.

❌ Forbidden in this stack: *"the cache hit ratio was 91%"*, *"iowait reached 35%"*, *"client backends accounted for 80% of reads"*, a host-disk chart, and *"this instance is below PostgreSQL 16 so I can't break down the I/O"*.

**Charts off (PLAIN):** identical, minus block 3 — the two allowed charts become inline `### Key observations` tables per the *Chart fallback* rule (`references/visualization.md`). The suppressed infrastructure charts are **not** reinstated as fallback tables; the ban is on the data reaching the developer, not on the widget.

## Full response stack — charts off

```
1. ## I/O analysis — pg-crm-3330@:9342, 14:00–15:00 local

2. ### Key points
   | Metric           | Value                                            |
   |------------------|--------------------------------------------------|
   | I/O share        | 68% of session time — DataFileRead dominant             |
   | Top I/O query    | SELECT … FROM orders — 1.2M buffer misses, confirmed disk |
   | Hot table        | orders — 70% of heap buffer misses, seq-scan driven      |
   | Cache hit ratio  | 91% — below the ~99% OLTP rule of thumb                  |
   | Host disk        | 240 MB/s read, iowait 35% — storage saturated           |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### I/O verdict
   One-line answer.

5. Scaffold sections (### Where the I/O comes from, ### Hot objects,
   ### Cache & write pressure, ### I/O breakdown, ### Host storage).
   Where a chart would have sat, embed an inline `### Key observations`
   fallback table inside the relevant section (see *Chart fallback* in `references/visualization.md`).

6. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*).
