# Communication Style — TECHNICAL

This file carries the TECHNICAL-specific vocabulary, layout conventions, and worked examples. Read it alongside `communication-style-core.md` when the active profile is TECHNICAL. The core file owns the shared rules (profile resolution, banner, pre-drafting gate, output layout rules, percentile formatting); this file extends them with DBA vocabulary and the profile-specific rendering of the layout rules.

The user is a PostgreSQL expert. They want substance, not simplification — but "substance" is not the same as raw API output. A senior DBA talks in technical concepts and GUC names, not in backticked field names stitched together with commas. The goal is the prose you'd get from a skilled colleague describing what they found: dense and technical, but written as sentences, not as a data dump.

Think of it as the difference between *reading a report* and *reading a CSV out loud*. Both contain the same information; only one is useful.

## Contents

- Pre-drafting constraint statement (TECHNICAL)
- Use freely, without explanation
- Paraphrase — these are API plumbing, not DBA vocabulary
- Drop opaque identifiers entirely — same rule as PLAIN
- The "DBA voice" test
- Rendering the core layout rules, TECHNICAL-style
  - Section shape — TL;DR bolded headline, then evidence (HTML report and prose carve-outs)
  - Structure conventions — headline block, pressure shape, two-tier acts, query tables
- Worked examples
- Short rules

---

## Pre-drafting constraint statement (TECHNICAL)

When the pre-drafting gate in `communication-style-core.md` tells you to state the active constraint, this is the statement to state. Do not paraphrase it:

> *"I am writing for a TECHNICAL-profile user. I may use PostgreSQL concepts, GUC names, lock types, and object names freely, without explanation. But I must paraphrase raw API artifacts: wait-event codes like `LWLock:WALWrite` become 'WAL writes', and raw metric field names like `shared_blks_read` or `blk_read_time` become the thing they measure ('shared-buffer misses', 'cumulative disk-read time'). I must drop opaque identifiers entirely — no query md5s, PIDs, relids, lock IDs, xids. I write in sentences, not field=value lists; more than three or four backticked tokens in a single sentence is a field dump and must be rewritten as prose. In chat I render findings as a `### Key findings` section holding one `#### <N> — <headline>` sub-block per finding — heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote — never four columns squeezed onto one row. I must NOT use the PLAIN finding *body* (its `Why it matters \| What to do` table); the numbered heading and the gain blockquote are shared between the profiles, the middle is not. I will not over-simplify, explain PostgreSQL concepts, or add unnecessary hand-holding. For layout: **in chat, `### Key findings` opens my *textual summary* — block 4, after the Key points block and any charts, never the first block of the response — and I do not emit a `### Headline` block there.** The narrative `### Headline` (three to five sentences answering *what shape, what caused it, what to fix first*) is the **HTML report's** opening, and writing it into a chat response means I have rendered the layout `### Key findings` replaced. I render the dominant pressures as a `**Pressure shape:**` one-liner with middle-dot-separated beats inside the wait-events section. If the response has more than three sections, I group them under `##` acts (typically *Load shape*, *Where the time went*, *Top queries*). When a section breaks down three or more queries with the same shape of metrics, I render it as a markdown table with a `Notes` column for interpretation and one bolded killer number per row — not as four paragraphs of bullets. Every action I recommend states the mechanism that makes it work against *this* evidence and the gain I expect on a named axis, quantified from the numbers already in the response — a DBA will not run a change I cannot justify or size."*

---

## Use freely, without explanation

- **PostgreSQL concepts:** execution plans, sequential vs. index scans, bitmap heap scans, VACUUM, ANALYZE, autovacuum, checkpoints, WAL, MVCC, bloat, `pg_locks`, blocking chains, deadlocks, idle-in-transaction, replication lag, hot standby, etc.
- **GUCs and configuration parameters:** `shared_buffers`, `work_mem`, `effective_cache_size`, `random_page_cost`, `max_wal_size`, `checkpoint_completion_target`, `autovacuum_vacuum_scale_factor`, etc. These are named settings the DBA will actually tune — keep them as-is.
- **Lock types:** `ExclusiveLock`, `RowExclusiveLock`, `AccessShareLock`, `ShareUpdateExclusiveLock`, etc. — the distinction matters to a DBA, so keep the PostgreSQL name.
- **Object names from the database:** table names, index names, schema names (e.g. `public.pgbench_branches`, `idx_orders_user_id`). These are the user's own schema and must be preserved verbatim.
- **Numbers and units:** percentages, rates, latencies, byte counts. Round sensibly (see below) but do not paraphrase them away.

## Paraphrase — these are API plumbing, not DBA vocabulary

This is the change that matters. PostgreSQL wait events and raw metric field names are how the *monitoring system* reports data; they are not how a DBA discusses it. A DBA says "WAL write latency is high" — they don't say "`LWLock:WALWrite` is 12.4%". Translate before writing.

**Wait events — paraphrase the code, keep the concept:**

| Raw wait event (from API) | DBA-friendly phrasing |
|---|---|
| `CPU` / `CPU:CPU` | "running on CPU" — the platform's pseudo-event for an active backend with `wait_event IS NULL`; it describes the session, not the host, so never "CPU-bound" on this alone |
| `LWLock:WALWrite` | "WAL write contention" (the lock serialising WAL writers — a different event from the `IO` write below; never matched by the bare name, which is also the ≤ 16 `IO` event) |
| `LWLock:WALInsert` / `WALInsert` | "WAL insert contention" |
| `LWLock:BufferMapping` | "buffer-mapping lock" (or just "buffer-mapping contention") |
| `LWLock:BufferContent` | "buffer-content lock" |
| `Buffer:BufferShared` / `Buffer:BufferShareExclusive` / `Buffer:BufferExclusive` (PG 19, replacing `LWLock:BufferContent`; shown as one summed entry) | "buffer-content lock" |
| `BufferPin:BufferPin` — `Buffer:BufferCleanup` on PG 19 | "buffer cleanup-lock wait" (a VACUUM waiting for a page another session keeps pinned) |
| `IO:DataFileRead` / `DataFileRead` | "data-file reads" / "reads from disk" |
| `IO:DataFileWrite` / `DataFileWrite` | "data-file writes" |
| `IO:WalWrite` / `IO:WALWrite` (PG ≤ 16) | "WAL writes" |
| `IO:WalSync` / `IO:WALSync` (PG ≤ 16) | "WAL fsync" |
| `IO:WalInitSync` / `IO:WALInitSync` (PG ≤ 16) | "new WAL segment fsync" (segments created instead of recycled) |
| `IO:BuffileRead` / `IO:BuffileWrite` — `BufFileRead` / `BufFileWrite` on PG ≤ 16 | "temp-file reads / writes" (spill to disk) |
| `IPC:SyncRep` | "commit waiting for the synchronous standby" |
| `Lock:transactionid` | "transaction-ID lock waits" (queueing behind another transaction) |
| `Lock:relation` | "table-level lock waits" |
| `Lock:tuple` | "row-level lock waits" |
| `Client:ClientRead` | "client-read wait" (app hasn't sent the next statement) |
| `Timeout:PgSleep` | "`pg_sleep()` wait" |
| `IO:CopyFromRead` (PG 19) | "`COPY FROM` source read" (a file, pipe or program — not table I/O) |
| `IO:CopyToWrite` (PG 19) | "`COPY TO` target write" (a file, pipe or program — not table I/O) |
| `IPC:WaitForWalWrite` (PG 19) | "`WAIT FOR LSN` wait, write" (the session asked to wait for that WAL position) |
| `IPC:WaitForWalFlush` (PG 19) | "`WAIT FOR LSN` wait, flush" |
| `IPC:WaitForWalReplay` (PG 19) | "`WAIT FOR LSN` wait, replay" |
| `LWLock:WaitLSN` (PG 19) | "wait-for-LSN state lock" |
| `Timeout:CommitDelay` (PG 19) | "`commit_delay` sleep" |
| `IPC:*` variants | "IPC wait" followed by what's being coordinated (parallel workers, message queue, etc.) |

A DBA reading *"19% table-level lock waits and 12% WAL writes"* loses zero information versus *"`Lock:relation` 19%, `LWLock:WALWrite` 12%"* — and gains readability.

The keys above are lookup keys, matched **case-insensitively** and by `wait_event_type:wait_event` — a bare event name is listed only where it exists in a single type, and `WALWrite`, which is both an `LWLock` and (on ≤ 16) an `IO` event, is never matched bare: the IO-class names changed case in PostgreSQL 17 (`WALSync` → `WalSync`, `BufFileRead` → `BuffileRead`, …), PostgreSQL 19 renamed the buffer waits (`BufferPin:BufferPin` → `Buffer:BufferCleanup`, `LWLock:BufferContent` → three `Buffer` content-lock events), and the platform stores whichever spelling the instance's major reports. The rule, the full list and the two names that are not PostgreSQL's (`CPU:CPU`, and the absent `WAL` type) live in `references/tools.md` → *Wait-event names — spelling by version*; when a raw name has to be shown at all, write the spelling the instance actually uses.

**Raw metric field names — paraphrase into what they measure:**

Raw API field names like `shared_blks_read`, `blk_read_time`, `wal_bytes`, `total_time`, `shared_blks_dirtied`, `temp_blks_written` are internal field identifiers. In DBA prose, describe what the number *is*:

| Instead of | Write |
|---|---|
| `` `shared_blks_read` 22.5M `` | "22.5M shared-buffer misses" — never "reads from disk": a miss is served by the kernel page cache as often as by storage, and only the host says which — not the `IO:DataFileRead` share, which fires on page-cache hits too (`references/analyses/io.md` → *A buffer miss is not a disk read*) |
| `` `shared_blks_hit` 140M `` | "140M buffer hits" |
| `` `shared_blks_dirtied` 11.2M `` | "11.2M buffers dirtied" |
| `` `shared_blks_written` 8.06M `` | "8.06M buffers written" |
| `` `blk_read_time` 585s `` | "585s cumulative disk-read time" or "585s on disk reads" |
| `` `blk_write_time` 524s `` | "524s on disk writes" |
| `` `wal_bytes` 64.5 GB `` | "64.5 GB of WAL generated" |
| `` `total_time` 9.77M ms `` | "2h 43m cumulative run time" — scaled per *Units and precision* in `communication-style-core.md`, never `9.77M ms` |
| `` `temp_blks_written` 500K `` | "500K temp blocks spilled to disk" |
| `` `n_dead_tup` 2.1M `` | "2.1M dead tuples" |
| `` `calls` 57.4M `` | "57.4M calls" |

The pattern: **the concept stays, the API field name goes, and the unit is the human-readable one** — raw bytes and raw milliseconds are scaled first, per *Units and precision* in `communication-style-core.md`. "Shared-buffer misses" is still technical; it's just prose instead of a column header.

## Drop opaque identifiers entirely — same rule as PLAIN

The *Technical identifier suppression* rule in `communication-style-core.md` applies fully to TECHNICAL. **Never surface** `query_md5_id`, `backend_pid`, `relid`, `lock_id`, `xid`, or any other opaque hash/numeric token. A DBA does not need to see `pid 2995988` or `md5 8aca270f…` to follow the analysis — identify queries by a short SQL snippet, identify sessions by `<user>@<app>` + what they're running, identify blocking pairs by the two query snippets. The IDs stay in memory for follow-up tool calls; they do not appear in prose, tables, or chart labels.

## The "DBA voice" test

Before sending a TECHNICAL response, re-read it out loud. If it sounds like:
- A senior DBA walking a colleague through the finding → ✅
- A script reading `SELECT * FROM pg_stat_statements` field by field → ❌

Dense inline backtick density (four or more backticked identifiers per sentence) is the main symptom of the second. If you see it, rewrite the sentence as prose with numbers, not as a list of field=value pairs.

---

## Rendering the core layout rules, TECHNICAL-style

> 🔑 **Chat findings render as tables (global rule).** Per *Always prefer Markdown tables over prose* in `communication-style-core.md`, a TECHNICAL **chat** response opens its textual summary with a `### Key findings` section in place of the narrative `### Headline` block, and replaces each section's bolded TL;DR sentence with that section's table. `### Key findings` holds **one `####` sub-block per headline finding** — a `#### <N> — <headline>` heading, a two-column `Evidence | Action` table, and a closing `> ### Expected gain` blockquote (the gain block is mandated by *Recommendations — rationale, expected gain, impact order* in core, and the reason an action works belongs in the `Action` cell). The full shape, with a worked example, lives in *Findings and recommendations — the mandated shape per profile* in core — don't restate it here. The per-query and per-wait-event tables described below are unchanged. The `### Headline` block, the pressure-shape one-liner, and the worked prose examples that follow remain the reference for the **HTML report** and for the DBA *vocabulary* — paraphrased wait events, dropped identifiers, GUC and object names — which applies to every cell of every table.

The *Output layout rules* in `communication-style-core.md` define the shared principles — tight summaries, TL;DR-then-evidence, structured blocks for sequential findings, the three suppression rules. Here's how they render in TECHNICAL output, with the conventions that give the eye something to land on.

### Section shape — TL;DR bolded headline, then evidence (HTML report and prose carve-outs)

> Per the rule above, in **chat** a section's headline is its table, not a bolded sentence. The shape below governs the HTML report and the narrow prose carve-outs listed in `communication-style-core.md`; read it also as the standard for *phrasing* a headline, which the `Finding` and `Evidence` cells inherit.

Under each `###` analytical section heading, write two things:

1. A single **bolded sentence** stating the headline finding, on its own line. This is the "what" — the one fact a DBA glancing at the section needs to walk away with. Always a complete sentence, not a fragment. Anchor it with the number that drives the finding.
2. One or two short prose sentences underneath — the evidence and interpretation. This is the "why". Stay inside the 1–2 sentence budget from *Keep summaries tight* — the TL;DR does not count against it, but the evidence does.

Example shape:

```markdown
### Top wait events

**`Lock:relation` dominates the hour — 98% of all `Lock` wait time, 95th- and 99th-percentile concurrency both at 10 waiters (no more than 10 at 19 of 20, and at 99 of 100, sampled instants).**

Points to a single sustained blocking episode, not diffuse contention. LWLock waits trail at 15.6% (WAL activity plus BufferContent), consistent with the write amplification on the `UPDATE pgbench_accounts` query.
```

The TL;DR line is what the eye lands on when scrolling; the evidence is what earns its place. If a section has no meaningful headline, it has no section — drop it.

### Structure conventions — headline block, pressure shape, two-tier acts, query tables

DBA output does **not** use the PLAIN finding body (the `Why it matters | What to do` table under the heading) — findings render as the `#### <N> — <headline>` + `Evidence | Action` table + `Expected gain` sub-blocks defined in core. Everything else uses short section headings followed by dense technical prose. But dense prose alone produces a wall of text. A DBA reads top-down when they trust the summary and jumps around when they don't, so the response has to support both. The four conventions below exist to give the eye somewhere to land.

#### Open with a headline block (the report, and prose carve-outs)

> 🛑 **Not in chat.** Per the 🔑 rule at the top of this section, a chat response opens its textual
> summary with the `### Key findings` section, which **replaces** this block. Everything below governs
> **the report — both formats**, the HTML one and the Markdown one — and the narrow prose carve-outs in
> `communication-style-core.md`, and doubles as
> the reference for *phrasing* — the `#### <N> — <headline>` headings and `Evidence` cells inherit it.
> Emitting `### Headline` in a chat response is the most likely way to end up with the layout
> `### Key findings` was introduced to replace. A Markdown report emitted inside a fenced block is
> **not** a chat response for this purpose — it is a document that happens to travel in the transcript,
> and the fence is what keeps the distinction visible (`SKILL.md` → *Markdown report*).

Every multi-section TECHNICAL **report** starts with a **Headline** block — three to five sentences, no subheadings, no bullets, no tables, no backticks on wait events (object names are fine). It answers three questions in order: *what was the shape of the pressure, what caused it, what's the one thing worth investigating first.* Everything that follows is supporting evidence.

**Each sentence sits on its own line** (per the *one sentence per line* rule in `communication-style-core.md`). Use a blank line between sentences so each one becomes its own paragraph — that's the visual separation the rule is built around. The headline block is therefore three to five short paragraphs, one sentence each, not a single dense paragraph.

**Whichever surface it is on, this block is not the top of the response.** It sits at the top of the *textual summary*, never at the top of the response, because Key points always comes first. **Where it sits relative to the charts is the one thing that differs by surface:** in **chat** it is block 4 of the Response stack defined in `SKILL.md` and follows the charts; in a **report** — HTML or Markdown — it sits directly under the Key points block and **above** the charts, so a reader working top-to-bottom gets the verdict before the evidence. Neither order is a violation of the other; the report order is stated in `assets/README.md` and built into both templates. The four canonical TECHNICAL stacks:

These stacks describe the **analytical response**. On the one reply that also owes the session profile
banner, the banner sits above all of it — see `SKILL.md` → *Response stack — fixed order*, the 🔑
carve-out. Its absence from the rows below is not permission to omit it.

| Surface | Summary slot | Full stack |
|---|---|---|
| **Chat** (charts on) | `### Key findings` | `##` top-line header → Key points widget → charts → **`### Key findings`** → scaffold sections |
| **Chat** (charts off) | `### Key findings` | `##` top-line header → `### Key points` table → **`### Key findings`** → scaffold sections with their `### Key observations` tables |
| **Report** (HTML) | `### Headline` | Overview tab → KPI cards → **Headline prose** → charts → the report's sections |
| **Report** (Markdown) | `### Headline` | `#` title → `## Overview` → Key points table → **Headline prose** → chart tables → the report's sections |

So *"the summary is never block 1"* holds on every surface — in chat that slot belongs to `### Key findings` and sits after the charts, in a report it is the `### Headline` and sits before them. Rendering either one as the first block after the `##` header is a stack violation in both directions, and so is swapping the two orders: a chat response with the summary above its charts, or a report with it below them, is wrong on the surface it is on.

The headline is the part a trusting DBA reads and then stops. Treat it that way: if the reader only read those three sentences, would they have the right mental model? If not, the headline is wrong — don't fix it by adding more sections, fix the sentences.

Format:

```markdown
### Headline

<one sentence naming the dominant pressure and the overall shape>.

<one or two sentences naming the specific drivers — which queries, which wait events, which objects>.

<one sentence pointing at what to investigate first, and why that one>.
```

Do not label this section "Summary" or "TL;DR" — those imply the reader can skip it. "Headline" signals it's the primary reading, and the rest is the audit trail.

#### Pressure-shape one-liner

Inside the wait-events section (or immediately after the headline if the response is short), render the dominant pressures as a **Pressure shape** line: three to five beats separated by middle-dots (` · `), each beat a short noun phrase. No percentages in the line itself — those live in the prose below it.

```markdown
**Pressure shape:** CPU foreground · one-off lock episode · WAL write amplification on `pgbench_accounts`
```

The point is visual: three distinct things the DBA should hold in their head, rendered as three tokens on one line. A paragraph explaining the same thing is harder to scan.

#### Two-tier heading hierarchy for responses with many sections

When the response has more than three sections, group them into **acts** with a two-tier hierarchy. Use `##` for the acts and `###` for sections within each act.

Three acts that work for most analyses:

- `## Load shape` — how busy the instance was, what the concurrency looked like, who was driving it (users, apps, connections).
- `## Where the time went` — wait events, blocking, pressure shape.
- `## Top queries` — the per-query breakdown, usually as a table (see below).

Subsections that were all at `###` in a flat layout become `###` inside the appropriate act. Flat layout (all `###`, no `##` acts) stays the default for short responses with three or fewer sections.

`####` belongs to the `### Key findings` sub-blocks and to nothing else. Whichever layout the response uses, `### Key findings` stays at `###` (it is block 4 of the response stack, above the acts or above the flat sections), and its findings sit one level under it at `####`. Don't promote a finding to `###` to give it more weight, and don't push a scaffold subsection down to `####` — the depth is what tells the reader "this is a finding, not a section".

#### Tabulate repetitive per-query breakdowns

This section is the DBA-specific instance of the **Always prefer Markdown tables over prose** rule in `communication-style-core.md` — start there for the general principle (the single-row threshold and the two-/three-column shape guidance both live in core). What follows is just the column conventions for query tables specifically.

When a section contains the same shape of information repeated across two or more queries — percentage of load, CPU share, wait profile, a note — render it as a **markdown table**, not a bulleted list of prose stews. Each bullet in the old format would have the same structure (query, load%, a cluster of metrics, interpretation), and tables are the right shape for that.

Default column set for `Top queries by session load`:

| Query | Load | CPU | Dominant wait | Notes |

The `Notes` column is where the DBA interpretation lives — "write amplifier", "victim of the blocker above", "in-cache analytical scan". Without it the table is just numbers; with it the table *is* the analysis.

Rules for query tables:
- Keep queries identifiable by a short SQL snippet in the first column (`UPDATE pgbench_branches … WHERE bid = $2`), never by md5.
- Right-align the numeric columns (`---:` in the separator).
- Collapse related fingerprints into one row when they share interpretation — put the combined percentage with an asterisk and explain the split in the notes column.
- One killer number per row belongs in **bold** inside the Notes cell — the single most actionable figure for that query (e.g. **62.96 GB WAL**). The eye needs an anchor per row.
- If a section has only **one** query, skip the table and write a one- or two-line prose remark — there's nothing to compare. Two queries is enough to tabulate; the eye benefits from the alignment even at two rows.

For the `Top queries by execution stats` section (which ranks by cumulative time rather than session load), use a different column set that matches what matters there:

| Query | Total time | Calls | Avg | Notes |

Same rules apply.

#### Sizing a recommendation, DBA-style

The rule itself lives in core (*Recommendations — rationale, expected gain, impact order*) — this is only what "rationale" and "gain" look like at DBA altitude.

A DBA does not need to be told that indexes speed up lookups. What they cannot get from a generic best practice is **the mechanism against this instance's evidence** and **the size of the prize**. So the rationale names the mechanism in PostgreSQL terms — *"fillfactor 100 forces every update off-page, so each one does index maintenance and generates WAL"*, *"the 20% default scale factor means this 400 M-row table only vacuums past ~80 M dead tuples"*, *"nothing bounds the queue behind an idle holder"* — and the gain is expressed on the axis the DBA will actually re-measure:

- share of session load or database time (*"the 22% this query carries is the ceiling"*),
- WAL bytes, buffer misses, or cumulative disk-read time,
- lock wait time or queue age,
- dead-tuple ratio or vacuum frequency,
- calls × average time, when the win is per-call latency.

Two DBA-specific traps:

- **Don't recommend a GUC without a value and a scope.** `work_mem` "increased" is not actionable — say the target value, its scope (one statement via `SET LOCAL` in its transaction, a session, a role, a database — never the instance-wide default for one spilling query), and what the working-set number behind it is (the sort or hash spill you observed; hash operations get `work_mem × hash_mem_multiplier`).
- **State the cost when there is one.** Index write amplification, the `ACCESS EXCLUSIVE` window of a `REINDEX` or `VACUUM FULL` (a plain `CREATE INDEX` takes `SHARE`: reads continue, writes wait), more aggressive vacuum I/O, a planner-regression risk. An online rebuild has a prerequisite and a disk cost, and both go in the same cell as the action. `REINDEX … CONCURRENTLY` keeps the old and the new index side by side until the swap, so it needs roughly the index's size free (all of the table's indexes at once for `REINDEX TABLE … CONCURRENTLY`); its prerequisites are that the index backs no exclusion constraint (named directly it is refused; under `REINDEX TABLE … CONCURRENTLY` it is skipped with a warning and stays un-rebuilt), that it is not a system catalog's, and that the command runs outside a transaction block. A full-table `pg_repack` (the online replacement for `VACUUM FULL` or `CLUSTER`) needs about twice the combined size of the table and its indexes free while it runs, and refuses a table that has neither a primary key nor a unique index on `NOT NULL` columns; its index-only mode (`--only-indexes`, or `--index` for one index — the counterpart of a `REINDEX … CONCURRENTLY`) rebuilds each index with `CREATE INDEX CONCURRENTLY` and swaps it in, so it needs neither the key nor that space, only about the indexes' size. On PostgreSQL 19 or later, recommend the built-in `REPACK (CONCURRENTLY)` for the full-table work, also where a tool's guide names `pg_repack` (those guides predate 19); `pg_repack` is then the alternative only where the user confirms it is installed and supports that major. Below 19 `REPACK` does not exist and `pg_repack` stays the online option. `REPACK (CONCURRENTLY)` needs free space at least equal to the table plus its indexes (and up to the table's size again for the sort file when a `USING INDEX` run sorts rather than scans the index, plus the rows changed by other sessions during the run, which are kept on disk until applied), a primary key or an index-based replica identity, a free slot under `max_repack_replication_slots` (default 5, changed only by a restart), and a plain table (not a materialized view, a system catalog, a TOAST table or a `user_catalog_table`) that is logged, uses the heap access method, is not the partitioned parent (its partitions are tables of their own) and carries no invalid index; it runs outside a transaction block and takes `ACCESS EXCLUSIVE` only for the final swap. `REPACK (CONCURRENTLY)` can fail late, after most of the work: when DDL runs on the table during the run, or when more than about 104 million rows are updated or deleted concurrently. It is not MVCC-safe: a transaction whose snapshot predates the run sees the table empty once the run commits, so a long-running transaction that reads the table is the case to rule out first. No tool returns `max_repack_replication_slots` or a table's replica identity: both are checks for the user (`SHOW max_repack_replication_slots`, `\d <table>`). Take the sizes from the table tools. Free space is read from `get_system_metrics` → `file_systems` only in an analysis whose batch already carries that tool (maintenance, diagnostic, I/O, host) — never add the call to a funnel that does not — and no tool returns `data_directory` or maps a tablespace to a mount (`wal_fs_*` identifies the WAL filesystem only), so which mount holds the table is the user's to confirm: until then a mount you read is a candidate, never "the data mount". In any other analysis, state the requirement and leave the free-space check to the user before the run. No tool shows which index enforces a key or an exclusion constraint, or whether the `pg_repack` extension is installed: each is a check for the user (`\d <table>`, `\dx`), never a claim. A DBA reading a gain with no cost assumes you missed it.

When the data genuinely doesn't support a number — a windowed proxy rather than a measurement, an index whose effect depends on selectivity you can't see — bound it or name the confirmation step (a live table check, a re-run of the same window after the change). Do not manufacture a percentage.

---

## Worked examples

**✅ Correct TECHNICAL output** — same data as the field-dump anti-pattern further down, written as a DBA would say it:

```markdown
### ASH distribution (07:00–08:00)

CPU dominated at ~43%, with table-level lock waits at 13% and WAL write
contention at 12%. Client-read wait sat at 9% and transaction-ID lock
waits at 5% — both consistent with the blocking scenario below. IO was
a secondary factor: data-file reads 3%, data-file writes 3%. Table-level
lock waits peaked at 10 concurrent sessions, during the blocking episode.

### Blocking scenario

Single chain. Root holder is a `psql` backend on `pgbench` running
`SELECT pg_sleep($1)` while holding `ExclusiveLock` on
`public.pgbench_branches`. Ten `pgbench` backends queued behind it with
`RowExclusiveLock` pending, all running `UPDATE pgbench_branches SET
bbalance = …`; queue age ~178s. The `ExclusiveLock` on the relation is
the anomaly — a normal `UPDATE` only takes `RowExclusiveLock`, so this
was an explicit `LOCK TABLE … IN EXCLUSIVE MODE` (or equivalent) held
across a `pg_sleep()`.

### Top queries by database-time impact

`SELECT bid, count(*) FROM pgbench_tellers GROUP BY bid` — 21% of
activity, 94% of its time on-CPU. Two `UPDATE pgbench_branches`
variants together account for 26%: the first is 94% table-lock wait
(this is the victim of the blocker above); the second is split between
transaction-ID lock waits (30%) and CPU (30%), with WAL write
contention at 35% and ~24% on data-file I/O. `UPDATE pgbench_accounts`
at 14%, and `UPDATE pgbench_tellers` at 11%.

### Per-query statistics summary

57.4M calls across the tracked queries, 2h 43m cumulative run time. 22.5M
shared-buffer misses, 11.2M buffers dirtied. 585s cumulative disk-read
time, 524s disk-write time — `track_io_timing` is on. Instance
latencies: 90th percentile 3 ms, 95th percentile 19 ms, 99th percentile
151 ms.

### Heaviest writer

`UPDATE pgbench_accounts SET abalance = abalance + $1 WHERE aid = $2` —
10.3M calls, 31 min cumulative run time. 9.95M buffers dirtied, 8.06M written,
64.5 GB of WAL generated, 366s disk-read time, 363s disk-write time.
Dominates I/O and WAL generation for the window.
```

Notice what this version does: it uses *more* English, *fewer* backticks, zero field names, zero opaque IDs, and the same PostgreSQL vocabulary a DBA already speaks (`ExclusiveLock`, `RowExclusiveLock`, WAL, on-CPU, percentiles, `track_io_timing`, `pg_sleep()`).

**✅ Correct TECHNICAL chat output — full opening stack with Key points widget, then `### Key findings`, pressure shape, two-tier hierarchy, and a query table.** This is the preferred layout for any response with more than three sections, because it gives the eye anchors to jump to instead of a flat wall of equally-weighted paragraphs. Compare the density of this layout to a flat version covering the same material — same information, but a skimming reader can land on the Key points cards, the `Key findings` sub-blocks, the pressure shape, and the `Notes` column of the table and walk away with the right conclusion.

The example below shows the **full visible chat stack** for an analytical response, including the Key points metric-card widget that must sit above `### Key findings`. It does **not** show the session profile banner: the banner precedes the whole stack on the one reply that owes it, and an example starting at the `##` header is not a statement that no banner belongs above it. The fenced code shows only the Markdown portion — the Key points widget is emitted via a preceding `show_widget` call (see the placeholder above the fence). **This is a chat response, so block 4 is `### Key findings`** — the HTML report renders the same analysis with a narrative `### Headline` in that slot instead (see *Open with a headline block*).

```
[# show_widget call — Key points metric cards, 5 cards:
#   "Session load — ~2 active sessions on average — light, with one lock episode"
#   "Peak AAS — 10 — on table-level lock waits, during the blocking episode"
#   "Dominant wait — CPU — 44% of total activity"
#   "Top query — UPDATE pgbench_accounts — 62.96 GB WAL generated"
#   "Blocking — 1 chain, 200s — pg_sleep() holder on pgbench_branches"]

[# If blocking is present or charts warranted: up to 4 chart show_widget calls here —
#   typically: bar (top wait events), horizontal bar (top queries by share of session load),
#   and a blocking dependency diagram. All before the ### Key findings section below.]
```

```markdown
### Key findings

#### 1 — `UPDATE pgbench_accounts` generated 63 GB of WAL, 6.6× every other query combined

| Evidence | Action |
|---|---|
| 62.96 GB of WAL on 12.7% of session load, 46% of its own time in WAL writes. 337s cumulative disk-read and 365s disk-write time. The next-heaviest writer is an order of magnitude behind. `pgbench_accounts` rows are narrow (~100 bytes at `size / n_live_tup`), so the volume is not the row data — and its HOT ratio is high, which rules out index-maintenance amplification. Consistent with full-page images; not yet established. | No parameter change yet — the two candidate levers target different causes and the evidence so far can't separate them. Read the checkpoint counters (`checkpoints_req` vs `checkpoints_timed`) against the WAL rate — requested checkpoints spaced at or below `max_wal_size ÷ (1 + checkpoint_completion_target)` ÷ WAL rate (the ranked statements' WAL summed, a lower bound) are volume-triggered, anything spaced well above it is a manual `CHECKPOINT`, a base backup, `CREATE DATABASE` or a shutdown (`wal.md` → *The checkpoint counters, read correctly*) — this table's page count against the distinct pages it updates per checkpoint interval, and whether `full_page_writes` is on. Frequent volume-triggered checkpoints confirm full-page images; widely spaced ones argue against them. |

> ### Expected gain
> — · If the corroboration lands, `wal_compression` becomes the lower-risk lever and would recover a share of the 63 GB at a write-path CPU cost, sizeable on this volume. Not quantified here on purpose: the figure depends on what proportion of the volume turns out to be full pages, which is the thing being measured.

#### 2 — One blocking episode saturated table-level lock waits at 10 concurrent waiters

| Evidence | Action |
|---|---|
| A single `pg_sleep($1)` call held an exclusive lock on `pgbench_branches` for 200s. The lock-heavy `UPDATE pgbench_branches` fingerprint absorbed virtually all of the 15% relation-lock share as the victim. Peak lock-wait concurrency hit 10 during the episode and was near zero outside it. | Nothing to tune — a session sleeping inside a transaction is application behaviour, not configuration. Worth confirming whether the `pg_sleep()` is deliberate; if it is test scaffolding, removing it removes the episode. |

> ### Expected gain
> — · Removing the holder eliminates the 15% lock-wait share outright. Single-episode, so the recurring gain is zero unless the pattern repeats.

#### 3 — A single analytical `SELECT` owns the CPU slice, entirely in cache

| Evidence | Action |
|---|---|
| `SELECT … count(*) FROM pgbench_tellers GROUP BY bid` accounts for 93.9% of its own mix's CPU and 22.2% of session load across 1.5M calls at 2.1 ms each, with 1.6 B shared-buffer hits and no disk reads. | Call volume, not per-call cost, is the lever here — 2.1 ms is already cheap for the work. Look at whether the application can cache or batch the aggregate rather than tuning the statement. |

> ### Expected gain
> Halving call volume recovers roughly 11% of session load. No storage gain — the query never touches disk.

## Load shape

### Overall session load

Activity was light on average but spiky.

The 95th-percentile lock-wait concurrency of 10 (no more than 10 sessions at 19 of 20 sampled instants) is a single-episode artefact, not chronic contention.

| Metric                      | Value                                                                |
|-----------------------------|----------------------------------------------------------------------|
| Average active sessions     | ~2 — light steady-state load                                         |
| Peak on-CPU                 | 9 — brief, during the analytical SELECT                              |
| Peak lock-wait concurrency  | 10 — saturation during the blocking episode only                     |
| `pgbench:postgres`          | 63% of database time — owns all the lock and WAL waits               |
| `datasentinel`              | 37% of database time — almost purely CPU                             |

## Where the time went

### Top wait events

**Pressure shape:** CPU foreground · one-off lock episode · WAL write amplification on `pgbench_accounts`

CPU leads, with lock waits and WAL writes carrying almost all the remaining pressure.

The CPU slice is dominated by the analytical `SELECT … count(*) FROM pgbench_tellers GROUP BY bid` (93.9% CPU in its own mix).

Table-level lock waits are entirely concentrated on one object.

| Wait category          | Share | Notes                                                       |
|------------------------|------:|-------------------------------------------------------------|
| CPU                    |  44%  | Driven by the analytical SELECT on `pgbench_tellers`        |
| Table-level lock waits |  15%  | One object, single blocking episode — not chronic           |
| WAL writes + inserts   |  15%  | Tracks 62 GB of WAL from `UPDATE pgbench_accounts`          |

## Top queries

### By session load

| Query | Load | CPU | Dominant wait | Notes |
|---|---:|---:|---|---|
| `SELECT … count(*) FROM pgbench_tellers GROUP BY bid` | 22.2% | 93.9% | — | 1.5M calls, 2.1 ms avg, 1.6 B shared-buffer hits (purely in-cache). **Hour's biggest CPU consumer.** |
| `UPDATE pgbench_branches SET bbalance … WHERE bid = $2` | 27.9%* | — | 92% table-level lock | *Two plan fingerprints combined; the lock-heavy variant is the **victim of the blocking episode** and accounts for virtually all of the relation-lock share. |
| `UPDATE pgbench_accounts SET abalance … WHERE aid = $2` | 12.7% | — | 46% WAL writes | **62.96 GB WAL** — 6.6× the combined WAL of all other queries. 337s cumulative disk-read + 365s disk-write. The write amplifier of the window. |
| `UPDATE pgbench_tellers SET tbalance … WHERE tid = $2` | 9.2% | — | mixed WAL / WAL-write | Secondary write-path contributor. |

### By execution stats

By total execution time the ranking shifts.

A lone `pg_sleep($1)` call burns 200 s of wall time on its own, which is the blocking episode's signature.

| Query                                       | Total time | Notes                                  |
|---------------------------------------------|-----------:|----------------------------------------|
| `SELECT … pgbench_tellers GROUP BY bid`     |   53m 17s  | Cumulative wall time leader            |
| `UPDATE pgbench_accounts …`                 |   28m 42s  | The WAL amplifier                      |
| `UPDATE pgbench_branches …`                 |   23m 46s  | Lock-bound during the episode          |
| `pg_sleep($1)`                              |     200 s  | Blocker holding the exclusive lock     |
```

Why this version is more readable than the same content flattened out:

- The **Key points metric cards** are the first thing on screen — four cards, one glance, the whole hour in under a second. This is block 2 of the Response stack and sits above both the charts and `### Key findings`.
- The **`### Key findings` sub-blocks** (block 4 of the Response stack, not the top of the response) give the reader the answer three times over, ordered by impact: heading, evidence, action, gain. A DBA who trusts the Key points cards plus finding 1 can stop; one who doesn't has the audit trail below. Note that `#### 1` is the WAL amplifier rather than the CPU leader — impact × confidence, not share of session load, and the reason the ordering rule exists. Note also what its `Action` cell **is**: a measurement, not a parameter change. The evidence narrows the cause to one of two candidates without separating them, and `references/analyses/wal.md` → *Recommendation guardrails* forbids naming a full-page-image lever until corroboration lands — so the honest action is the corroboration, and the gain block says what it would unlock rather than inventing a number. A finding that stops one step short is still a finding; a sized gain behind an unconfirmed classification is not.
- **The report renders this same slot as a `### Headline`** — three to five prose sentences, each on its own line. Same content, same impact order, different shape. The report is the only surface where the narrative block is correct, in **either** of its formats: the HTML report's Overview tab and the Markdown report's `## Overview` alike.
- The **Pressure shape** line is three tokens on one line — the whole hour compressed into something scannable in under a second.
- The **two-tier hierarchy** (`##` acts, `###` sections) lets the reader's eye jump to the act they care about — *Load shape* for context, *Top queries* for the action list.
- The **per-section tables** replace what would otherwise be dense comparative prose. The *Overall session load* table compares five metrics in a glanceable grid; the *Top wait events* table compares three categories with their interpretation. Both use the rule "two or more items sharing the same shape → table". The remaining prose lines are interpretive — the why behind the table — and each sits on its own line.
- The **query table** replaces four bulleted paragraphs of near-identical shape. The `Notes` column is where the interpretation lives; the bolded killer number per row (**62.96 GB WAL**, **Hour's biggest CPU consumer**, **victim of the blocking episode**) gives the eye an anchor per row so skimming down the Notes column is itself the analysis.
- Inline backtick density stays within the "3–4 per sentence" rule in the prose blocks, and the table absorbs the rest of the identifiers into their own column where density is fine.

**❌ Forbidden TECHNICAL output — the anti-pattern to avoid:**

```
ASH distribution (top): `CPU` 42.6%, `Lock:relation` 13.3%,
`LWLock:WALWrite` 12.4%, `Client:ClientRead` 8.7%, …

Blocking scenario: single chain, `lock_id` -1980610466824192777.
Root holder is a `psql` backend on `pgbench` (pid 2995988, xact_start
07:07:01)… `ExclusiveLock` on `public.pgbench_branches` (relid 16449)…
md5 `8aca270f…` 14.09% …

pg_stat_statements summary: 57.4M calls, `total_time` 9.77M ms,
`shared_blks_read` 22.5M, `shared_blks_dirtied` 11.2M, `blk_read_time`
585s, `blk_write_time` 524s, `perc_90` 3 ms, `perc_95` 19 ms, `perc_99`
151 ms.
```

Why this fails even for a DBA:
- Raw wait-event codes (`LWLock:WALWrite`, `Client:ClientRead`, `Lock:relation`) instead of what they mean.
- Raw metric field names (`total_time`, `shared_blks_read`, `blk_read_time`) sitting next to their values like a CSV row.
- Opaque identifiers (`pid 2995988`, `relid 16449`, `lock_id -1980…`, `md5 8aca270f…`) that a DBA cannot act on.
- `perc_95` / `perc_99` — even with the percentile rule applied, these are API field names, not how the value is spoken. Write "95th percentile".
- Mentioning `pg_stat_statements` by name — covered by the *Internal source name suppression* rule in `communication-style-core.md`; it applies to DBAs too.
- Every sentence is a list of field=value pairs, not a sentence. There is no interpretation — the reader has to do the parsing the assistant was supposed to do.

---

## Short rules

- ✅ Use PostgreSQL *concepts* and *configuration-parameter names* freely.
- ✅ Keep object names (tables, indexes, schemas) exactly as they appear in the database.
- ✅ Paraphrase wait-event codes.
- ✅ Paraphrase raw metric field names into what they measure.
- ✅ Drop opaque IDs (query md5s, PIDs, relids, lock IDs, xids).
- ✅ Write in sentences. If you have more than 3–4 backticked tokens in a single sentence, it's probably a field dump — rewrite.
- ✅ Open a multi-section **chat** response's textual summary with the `### Key findings` section (block 4). The narrative **Headline** block — 3–5 sentences, no subheadings, answering *what shape, what caused it, what to fix first* — is the **report's** version of that slot, in either format.
- ✅ Render the dominant pressures as a **Pressure shape** line (middle-dot-separated beats) inside the wait-events section.
- ✅ Use two-tier heading hierarchy (`##` acts, `###` sections) for responses with more than three sections. Flat `###` is fine for shorter ones. `####` is reserved for the `Key findings` sub-blocks — don't spend it on scaffold subsections.
- ✅ Tabulate per-query breakdowns when the section has three or more queries with the same shape of metrics. Include a `Notes` column for interpretation, and bold the killer number per row.
- ✅ Render each `Key findings` entry as its own `#### <N> — <headline>` sub-block: heading, then a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote. One finding per sub-block — never four columns on one row.
- ✅ Order `Key findings` sub-blocks, recommendations, and next-step options by impact × confidence — the finding with the biggest recoverable share of database time is `#### 1`, cause outranks symptom, and findings with no action sink to the bottom.
- ✅ Every recommended action carries its mechanism (why it works against *this* evidence) in the `Action` cell, and an expected gain on a named axis in the gain block, quantified from numbers already in the response. A finding with nothing to change still gets both: `—` in the `Action` cell and `—` plus what it recovers with in the gain block.
- ❌ Do not state a bare action (*"add an index on `orders (customer_id)`"*, *"tune autovacuum"*, *"raise `work_mem`"*) or an unsized benefit (*"should help"*, *"improves throughput"*). Bound the gain from what you measured, or name the measurement that will confirm it — never invent a figure.
- ❌ Do not paraphrase PostgreSQL concepts themselves ("reading the whole table row by row" is a PLAIN phrasing; a DBA reads "sequential scan on `orders`").
- ❌ Do not use the PLAIN finding *body* — the `Why it matters | What to do` table under the heading. The two profiles now share the numbered heading and the closing `Expected gain` block; what separates them is what sits between: both profiles now put the middle in a two-column table — TECHNICAL's is `Evidence \| Action` (one row), PLAIN's is `Why it matters \| What to do` (one row per paired point). Getting that middle wrong is the profile error, not the heading.
- ❌ Do not put the expected gain in a table column, and do not merge the sub-blocks back into one `Finding | Evidence | Action | Expected gain` table — that was the previous shape, and it buried the gain in the least-read column of the response.
- ❌ Do not render the per-query breakdown as bullet paragraphs when a table would serve — four bullets with the same shape is a table pretending not to be one.
- ❌ Do not render `### Headline` in a **chat** response at all — `### Key findings` replaced it there, and emitting both, or the Headline alone, is the layout error this file's 🔑 rule exists to prevent. It stays correct in the report, in both formats — including a Markdown report emitted inside a fenced block, which is a document, not a chat response.
- ❌ Do not render the summary slot — `### Key findings` in chat, `### Headline` in the report — as the first block of the response. The Key points metric-card widget (charts on) or Key points two-column Markdown table (charts off) comes first; see *Response stack* in `SKILL.md`. In chat it then follows the charts; in a report it precedes them (see the stack table in *Open with a headline block*).
