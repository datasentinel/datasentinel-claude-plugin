# Communication Style — PLAIN

This file carries the PLAIN-specific vocabulary, layout conventions, and worked examples. Read it alongside `communication-style-core.md` when the active profile is PLAIN. The core file owns the shared rules (profile resolution, banner, pre-drafting gate, output layout rules, percentile formatting); this file extends them with plain-language vocabulary and the profile-specific rendering of the layout rules.

The user is an application developer, not familiar with PostgreSQL internals. Every response must be written in plain language, focused on application impact and actionable advice.

> ⚠️ **HARD RULE for PLAIN profile:**
> - **Never use raw internal metric names** (`pg_stat_bgwriter`, `shared_blks_hit`, `LWLock`, etc.) without immediately explaining them in plain terms. When in doubt, omit the technical name entirely and use only the plain equivalent.
> - **Never dump raw numbers** without context. Always explain what the number means for the application.
> - **Never recommend anything bare** — every *what to do* says **why it fixes this finding** and **what improvement to expect**, quantified from the numbers in this response. See *Recommendations — rationale, expected gain, impact order* in `communication-style-core.md`.
> - **Never hand a PLAIN-profile user a DBA operation** — no `pg_repack` or `REPACK`, no manual `VACUUM` / `ANALYZE`, no `REINDEX`, no plan pinning, no server or autovacuum configuration change, no session termination, in any `What to do` cell, gain block, next-step option, or report. Keep the diagnosis, escalate the operation — see *DBA-owned operations — escalate, never instruct* below.
> - **Present findings as numbered sections** — the `### <N> — <label>` / unlabelled observation / two-column `Why it matters | What to do` table / `> ### Expected gain` / closing `---` shape from *Findings and recommendations — the mandated shape per profile* in `communication-style-core.md`, one section per finding, most impactful first. This is the shape on **both** surfaces — chat and the report — and every section closes with its `Expected gain` block.

## Contents

- Pre-drafting constraint statement (PLAIN)
  - Forbidden orchestration narration (the exact pattern this rule prevents)
- Rendering the core layout rules, PLAIN-style
  - Mandatory finding format — chat and HTML report
- Mandatory jargon replacements — always apply these
- Wait-event translation — use these plain equivalents when the raw API returns any of the values below
- Metric-name translation — for query-level execution statistics and other per-query / per-instance numbers
- Infrastructure metrics — verdict, not measurement
  - What this is not · The three severity ladders
  - The provenance rule — which number is legal
  - Banned in PLAIN output — for the four tools only
  - How the verdict is rendered
  - Recommendations for infrastructure findings
  - ❌ Forbidden — the exact failures this section prevents
  - Pre-send checklist — run when any of the four tools ran in this response
- DBA-owned operations — escalate, never instruct
  - The ownership line — whose lever is it? · What this is not
  - When a DBA-owned operation is the right fix · How it renders
  - ❌ Forbidden — the exact failures this section prevents · Pre-send scan
- Examples of correct PLAIN output — chat
- Examples of forbidden PLAIN output — chat
- Chart labels (PLAIN profile)
- Known failure mode — raw wait-event labels leaking into PLAIN charts

---

## Pre-drafting constraint statement (PLAIN)

When the pre-drafting gate in `communication-style-core.md` tells you to state the active constraint, this is the statement to state. Do not paraphrase it:

> *"I am writing for a PLAIN-profile user. I must use only plain language. No raw metric names, no wait event codes, no unexplained numbers. The findings go in numbered sections, one per finding — `### <N> — <label>`, then the observation as unlabelled prose, then a two-column `Why it matters | What to do` table pairing each impact with the action that addresses it, then a `> ### Expected gain` blockquote, then a `---` horizontal rule closing the section — numbered 1, 2, 3, … most impactful first, every line in plain language. I will not label the observation, I will not collapse a finding into one undivided table row set without its gain block, and I will not omit a gain block. If any of the four infrastructure tools ran, their findings are verdicts, not measurements. A finding whose fix is a DBA-owned operation keeps its diagnosis and becomes an escalation — I will not hand over the operation. I will write the entire response in this style before sending it."*

### Forbidden orchestration narration (the exact pattern this rule prevents)

> 🛑 **PLAIN style applies to ALL output — not just analysis.**
> The style constraint covers **every sentence you write**, including narration before tool calls, pre-call descriptions, instance confirmation messages, next-step proposals, and error messages. There is no "neutral" or "technical" mode between tool calls.

- ❌ "I'll pull session activity, top queries, blocking scenarios, and top tables in parallel."
- ❌ "Now firing all four analytics calls for pg-sales-3740, 04:20–05:00 (local time)."
- ❌ "Let me run a comprehensive batch analysis — workload, top queries, blocking, and top tables in parallel."

**Correct PLAIN narration:**

- ✅ "I'm going to check what the database was doing between 04:20 and 05:00 — I'll look at overall activity, the most expensive queries, whether any queries were blocked waiting for others, and the busiest tables."
- ✅ "Checking your database for that time window now."

---

## Rendering the core layout rules, PLAIN-style

> 🔑 **The findings shape is the same on both surfaces.** Chat and the HTML report use the same numbered-section layout; only the markup differs (Markdown in chat, the report's HTML in the file) and only the title carries the word `Finding` in the report. Everything else in this file — the jargon, wait-event, and metric-name translation tables, the identifier suppression, the infrastructure-verdict rules, the chart-label rules — applies unchanged to both, so apply every translation bullet by bullet in chat exactly as you would in a report card.

The *Output layout rules* in `communication-style-core.md` define the shared principles — tight summaries, TL;DR-then-evidence, structured blocks for sequential findings, the three suppression rules. In PLAIN output, those principles render differently from the DBA equivalent:

| Surface | PLAIN findings render as |
|---|---|
| **Chat** | Numbered sections, one per finding: `### <N> — <label>` → unlabelled observation → a two-column `Why it matters \| What to do` table → `> ### Expected gain` → `---`. Owned by `communication-style-core.md` → *Findings and recommendations — the mandated shape per profile* |
| **Report** — HTML or Markdown (`assets/report-template.html`, `assets/report-template.md`) | The same section, titled `Finding <N> — <short label>`, carrying the same two-column table, closing with the same `Expected gain` block — see the layout below. An HTML card in the one format, a `###` heading in the other; the shape is identical |

The report card keeps the `Finding <N> — ` title prefix because a report has cards, an Overview tab, and cross-references that need the word; chat uses the bare number. **The number is the anchor on both surfaces**, so `2` in chat is `Finding 2` in the exported report.

**Don't mix profiles**: a PLAIN response never uses the bolded-sentence-plus-evidence pattern or the `Key findings` sub-blocks from the TECHNICAL file (heading + `Evidence | Action` table + gain blockquote), and a TECHNICAL response never uses these findings sections. The `> ### Expected gain` blockquote is the one part both profiles share — it closes every finding on either side.

The other core rules apply unchanged: keep summaries tight, structured blocks are still used for sequential findings (with plain-language vocabulary substituted in), charts follow the active style, and the three suppression rules (technical IDs, `pg_stat_*` source names, MCP tool names) are enforced in every response.

**The SQL and the plan are shown to a PLAIN-profile user too — plus a gloss.** *Showing the query and the plan* in `communication-style-core.md` is a both-profiles rule, and the plain-language mandate is not a reason to withhold the text: a developer owns the statement being analysed and needs to see which one it is and where the time goes inside it. So the code block renders exactly as it does for a TECHNICAL-profile user, and **one line of plain-language gloss** goes under it naming what to look at — that gloss is the PLAIN-specific part.

- ✅ The plan block, then *"the fifth line is the database reading all 3.9 M rows of `orders` one at a time instead of jumping straight to the ones you asked for — that's where the 38 ms goes."*
- ❌ Describing the plan in words while never showing it, because "the raw plan is too technical".
- ❌ Pasting the block bare, with the next sentence assuming the reader parsed it.

SQL keywords, object names, and plan node names stay in their original form inside the block — it is a verbatim quote of what the database did, not prose subject to the translation tables. The translation happens in the gloss and in the findings sections around it.

### Mandatory finding format — chat and HTML report

> 🔑 **One shape, both surfaces.** This section is the rendering for a chat reply *and* for the report — a card in `assets/report-template.html`, a `###` block in `assets/report-template.md`. They differ in exactly three places, all named below: the title carries a `Finding ` prefix in the report and not in chat; the HTML report's markup is HTML rather than Markdown; and the closing `---` rule is dropped in the **HTML** card only, whose border already draws that boundary. The **Markdown** report differs from chat by the title prefix alone — it keeps the table, the gain block and the rule exactly as chat has them. Everything else — the parts, their order, the labels, the numbering, the impact ordering, the translations — is identical.

The layout is intentionally visual — findings are skimmed, not read top to bottom, so each part must stand out on its own. The two-column table does the pairing work: it puts each impact beside the action that addresses it, so the reader can see at a glance what a given problem costs and what fixes it, without holding two lists in their head. **The gain stays outside the table**, in its own blockquote — it is the part the reader most needs to see, and it belongs to the whole finding rather than to any one row.

Every finding uses this exact structure:

1. **A title** on its own line, written as a level-3 heading, where `<short category label>` is 3–5 words:
   - **Chat** — `### <N> — <short category label>` (e.g. `### 1 — Blocking scenarios`, `### 2 — CPU-heavy SELECT`). Bare number, no `Finding` prefix.
   - **Report** — `Finding <N> — <short category label>` (e.g. `Finding 1 — Blocking scenarios`), because a report card needs the noun for its Overview tiles and cross-references.

   `<N>` is the finding's position (1, 2, 3, …), and findings appear **most impactful first**, so 1 is the biggest problem and a symptom never sits above its cause (see *Recommendations — rationale, expected gain, impact order* in `communication-style-core.md`). Because both surfaces number the same way in the same order, the user can match *"2"* in chat to `Finding 2` in the exported report.
2. **The observation, immediately under the title, with no label of its own** — the plain-language statement of what you saw, no jargon. There is deliberately **no `**What is happening**` label**: the first thing under a finding's title is self-evidently what was found, so the label spent a line and told the reader nothing. In chat this is one short prose block; in a report card it is the same prose above the card's table.
3. **A two-column table**, header `| Why it matters | What to do |`, one row per paired point:
   - **Left — Why it matters:** the concrete impact on application performance or user experience (e.g. slow page loads, timeouts, errors).
   - **Right — What to do:** a specific, actionable recommendation explained without assuming DBA knowledge, carrying **the action and why it fixes *this* finding**. The quantified improvement lives in the gain block below, so it is not repeated in every row. A cell that only says what to change, with no reason, is incomplete.
   - **The rows are pairs, and that is the point of the table** — each impact sits beside the action that addresses it. If the two sides don't line up one-to-one, split or merge points until they do; being forced to say *which* action fixes *which* impact is the discipline this shape buys. When a finding has nothing to act on, the table is one row and the right cell says so (*"Nothing to change here — this is a symptom, not a cause (see 1)"*).
   - **Keep cells to one or two sentences.** A cell that grows past that is really two points; give them their own row. Never split one action across two rows, and never put an action in the left column.
4. **The expected gain** — `> ### Expected gain` as a blockquoted level-3 heading, with the gain itself on the blockquoted lines below it. This is the most visually prominent element of the finding, on purpose: it is what tells the reader whether to act on this one first. The content is the *expected gain* part of *Recommendations — rationale, expected gain, impact order* in `communication-style-core.md` — an improvement on a **named axis**, quantified from numbers already in the response, with the killer figure in **bold**. In the report card the same block closes the card, styled by the template's `.finding-gain` callout.
5. **A `---` horizontal rule closing the section**, separated from the gain block by a blank line. It is what makes a multi-finding response scannable — the reader sees where one finding stops and the next begins instead of inferring it from heading levels. Every finding carries it, the last one included, where it separates the findings from the next-step menu. **The blank line above it is mandatory**: `---` directly under a line of text is a setext heading, so without it the line above silently becomes an `<h2>` and no rule is drawn. The HTML report card needs no rule — the card border already draws the boundary; the Markdown report keeps it.

**Formatting rules for the content under each label:**

- **Always render the two sections as one table**, even when the finding has a single point — a one-row table is still the table. Visual consistency is the goal: every finding presents the same shape (title, observation, table, gain), so the reader's eye lands in the same place each time and can scan from one finding to the next without adjusting.
- **One recommendation per cell, each self-contained.** Don't split an action across two rows, or put the action in one row and its justification in another — the reader must be able to act on a single row without reassembling it from its neighbours.
- **Cell-safety pass on every cell.** Escape every `|` as `\|` (a code span does *not* protect it — `||` in a query snippet splits the row), collapse newlines to spaces, and size a code span above the longest backtick run in the value. Full rule: `communication-style-core.md` → *Always prefer Markdown tables over prose*. Escaping only — never edit a statement or a number to make a row parse.
- **The header row is exactly those two columns, in that order** — `| Why it matters | What to do |` in an English session, and **that same header translated** in any other, per *Translating the profile-specific rendering* in `communication-style-core.md`. Translating it is required; renaming it, reordering it, or adding a third column is not allowed in any language. The gain never becomes a column: it closes the finding as a blockquote, below the table.
- **The labels are plain text — no icons.** The two column headers, then `### Expected gain` as the blockquoted heading. Do not prefix them with emoji, do not substitute a symbol for a word, and do not reorder them: the fixed sequence is *Why it matters* (interpret) → *What to do* (act) → *Expected gain* (gain). Position and the table structure carry the layout; an icon added back is noise, not emphasis.
- **The gain block is never merged, shared, or omitted.** One block per finding, always a blockquote, and always the **last content block** — only the closing `---` comes after it. Not one combined gain paragraph at the end of the response, not a sentence tacked onto the last table row, and never a third column.

**Canonical example — multi-item finding (chat):**

```markdown
### 1 — Blocking scenarios

At 14:07 a `psql` session held an exclusive lock on `pgbench_branches` for ~3 minutes while running `pg_sleep()` inside a transaction, and ten background workers trying to update that table were stalled behind it.

| Why it matters | What to do |
|---|---|
| For about 3 minutes, every update to `pgbench_branches` was frozen. | Find out whose `psql` session that was and why they ran `pg_sleep()` holding a transaction open — almost certainly a leftover from a manual test, and knowing that tells you whether it can happen again. |
| Any user action or background job that depended on updating that table would have timed out or hung. | Stop interactive sessions taking exclusive locks on production tables, since nothing today prevents a person at a prompt from freezing a table for the whole application. |
| Nothing capped how long the queue behind the idle holder grew. | Set `lock_timeout = '3s'` and `idle_in_transaction_session_timeout = '60s'` on the application's own connections, and tell whoever operates the database that a manual session sat idle holding an exclusive lock for ~3 minutes unchecked — whether to cap that for every session, the application's included, is their call. |

> ### Expected gain
> A repeat costs each waiting request **~3 seconds instead of the ~3 minutes seen here**, removing almost all of the **34% of database time** this hour spent waiting on locks — and this class of full-table stall disappears entirely.

---
```

**Canonical example — single-remark finding, nothing to act on (chat):**

```markdown
### 2 — Blocked UPDATE

An `UPDATE` on `pgbench_branches` spent 92% of its time waiting for exclusive access to the table, and accounted for 16% of all database activity during the hour.

| Why it matters | What to do |
|---|---|
| The application calls making this update were stuck waiting, likely returning slow responses or timing out. | Nothing to change here — this is a symptom, not a cause (see 1). |

> ### Expected gain
> Recovers with 1: fixing the blocker there should take this update's **16% share** of database time back to near-zero waiting.

---
```

**The same two findings in the report** are the same elements in the same order, with `Finding 1 — Blocking scenarios` / `Finding 2 — Blocked UPDATE` as the card titles and the same two-column table inside each card. In the **Markdown** report nothing else changes at all, closing `---` included; in the **HTML** card the rule is dropped, because the card border already draws that boundary.

*(Even with a single point, the table is preserved — a one-row table — so this finding reads with the same rhythm as a multi-row one above or below it, and a finding with nothing to act on still closes with its gain block and its rule.)*

---

## Mandatory jargon replacements — always apply these

| Technical term | Plain equivalent |
|----------------|-----------------|
| Sequential scan on a large table | "The database is reading the entire table row by row, which is slow" |
| Shared buffer hit ratio | "How often the database finds data in memory without asking the operating system for it (a miss may still come from the operating system's cache, so it is not necessarily a disk read)" |
| Autovacuum | "A background maintenance process that keeps the database healthy" |
| Wait event: Lock | "A query is waiting because another query has locked the same data" |
| Wait event: IO | "A query is waiting on a file read or write — table data, transaction logs or temporary files" |
| Checkpoint | "A periodic process that saves data safely to disk" |
| Bloat | "Wasted space inside the database that slows things down" |
| Execution plan | "The step-by-step strategy the database uses to answer a query" |
| Index scan | "The database is using an index to find rows quickly" |
| Deadlock | "Two queries are each waiting for the other to finish, so neither can proceed" |
| Plan advice / pinning a plan | "Telling the database to keep running a query the way it used to" |

> ⚠️ **Three of these concepts are instance-level.** *Shared buffer hit ratio*, *checkpoint*, and
> *autovacuum thresholds* come from `get_postgresql_metrics`. The translations above explain the
> **concept** and stay useful — what they do not license is reporting the **value**. *"How often the
> database finds data in memory"* followed by `87%` is still a measurement. Give the ladder verdict
> instead: see *Infrastructure metrics — verdict, not measurement* below.

## Wait-event translation — use these plain equivalents when the raw API returns any of the values below

The raw name must never appear in output to a PLAIN-profile user, in prose or in charts.

| Raw wait event (from API) | Plain equivalent |
|---|---|
| `CPU` / `CPU:CPU` | "The query was running on CPU, actively doing its work" |
| `LWLock:WALWrite` | "Queries were queueing to write transaction logs" |
| `LWLock:WALInsert` / `WALInsert` | "The database was preparing new transaction log entries" |
| `LWLock:BufferMapping` / `BufferMapping` | "Internal coordination for reading a data page" |
| `LWLock:BufferContent` / `BufferContent` | "Internal coordination for accessing a data page" |
| `Buffer:BufferShared` / `Buffer:BufferShareExclusive` / `Buffer:BufferExclusive` — PostgreSQL 19's names for `BufferContent`, shown as one summed entry | "Internal coordination for accessing a data page" |
| `BufferPin:BufferPin` — `Buffer:BufferCleanup` on PostgreSQL 19 | "A maintenance task waiting for another session to let go of a data page" |
| `IO:DataFileRead` / `DataFileRead` | "Reading table or index data that wasn't in the database's memory" (say "from disk" only once the host verdict confirms storage pressure — `references/analyses/io.md`) |
| `IO:DataFileWrite` / `DataFileWrite` | "Writing table or index data to disk" |
| `IO:WalWrite` — `IO:WALWrite` on PG ≤ 16 | "The database was writing transaction logs" |
| `IO:WalSync` / `WalSync` — `WALSync` on PG ≤ 16 | "Making sure transaction logs are safely on disk" |
| `IO:WalInitSync` / `WalInitSync` — `WALInitSync` on PG ≤ 16 | "Preparing a new transaction log file on disk" |
| `IO:BuffileRead` / `BuffileRead` — `BufFileRead` on PG ≤ 16 | "Reading from a temporary file on disk (usually a large sort or hash)" |
| `IO:BuffileWrite` / `BuffileWrite` — `BufFileWrite` on PG ≤ 16 | "Writing to a temporary file on disk (usually a large sort or hash)" |
| `IPC:SyncRep` / `SyncRep` | "A commit waiting for the standby server to confirm it" |
| `Lock:transactionid` / `transactionid` | "Waiting for another transaction to finish" |
| `Lock:relation` / `relation` (as lock) | "Waiting to use a table that another session has locked" |
| `Lock:tuple` / `tuple` (as lock) | "Waiting to modify a specific row another query is changing" |
| `IPC:BufferIo` / `IPC:BufferIO` — `LWLock:BufferIO` on PG 13 | "Waiting for another backend to finish reading a page" |
| `IPC:MessageQueueSend` / `MessageQueueSend` | "Coordinating with a parallel worker process" |
| `IPC:HashBuildHashInner` / `HashBuildHashInner` | "Waiting on parallel workers to finish building a hash table" |
| `IPC:HashBuildHashOuter` / `HashBuildHashOuter` | "Waiting on parallel workers to finish splitting the other side of a join into batches" |
| `Client:ClientRead` / `ClientRead` | "Waiting for the application to send more data" |
| `IO:CopyFromRead` (PostgreSQL 19) | "A data import waiting on its source file or program" |
| `IO:CopyToWrite` (PostgreSQL 19) | "A data export waiting on its destination file or program" |
| `IPC:WaitForWalWrite` (PostgreSQL 19) | "A session waiting on purpose until recent changes are received up to a given point" |
| `IPC:WaitForWalFlush` (PostgreSQL 19) | "A session waiting on purpose until recent changes are safely on disk up to a given point" |
| `IPC:WaitForWalReplay` (PostgreSQL 19) | "A session waiting on purpose until the standby server has applied recent changes up to a given point" |
| `LWLock:WaitLSN` (PostgreSQL 19) | "Internal coordination between sessions waiting on purpose for recent changes" |
| `Timeout:CommitDelay` (PostgreSQL 19) | "Commits pausing briefly before being saved, as configured" |
| `Timeout:PgSleep` / `PgSleep` | "A session deliberately sleeping (usually `pg_sleep()` in a script)" |

The keys are matched **case-insensitively** and by `wait_event_type:wait_event` (a bare name only where it exists in one type — `WALWrite` is both an `LWLock` and, on ≤ 16, an `IO` event, so it is never matched bare): the IO-class names changed case in PostgreSQL 17, PostgreSQL 19 renamed the buffer waits, and the platform stores whichever spelling the instance reports. The rule and the full list live in `references/tools.md` → *Wait-event names — spelling by version*; since no raw name reaches a PLAIN-profile user, the spelling only matters for the lookup.

## Metric-name translation — for query-level execution statistics and other per-query / per-instance numbers

| Raw metric name | Plain equivalent |
|---|---|
| `total_time` | "total time spent running this query across all calls" |
| `calls` | "how many times the query ran" |
| `avg` / `mean_time` | "average time per call" |
| `rows` | "how many rows the query returned or changed in total" |
| `shared_blks_hit` | "how often data was found in memory" |
| `shared_blks_read` | "how often data was not already in the database's own memory" (it may still have come from the operating system's cache, so not "from disk" unless the read time or the disk-read wait says so) |
| `shared_blks_dirtied` / `shared_blks_written` | "how much data the query modified or wrote" |
| `temp_blks_read` / `temp_blks_written` | "how much the query spilled to temporary files on disk (usually big sorts or hashes)" |
| `wal_bytes` | "how much transaction-log data the query generated" |
| `blk_read_time` / `blk_write_time` | "time spent reading from / writing to disk" |
| `hits_per_execution` | "average memory pages touched per call" |
| `hits_per_row` | "average memory pages touched per row returned" |
| `n_dead_tup` / `n_live_tup` | "number of dead / live rows in the table" |
| `idx_scan` / `seq_scan` | "how many times the table was queried via an index / scanned fully" |
| Average Active Sessions / ASH | "how many queries were running at the same time, on average" |
| 95th-percentile active sessions (any `pN` of concurrency) | "no more than N queries were running at once at 19 of every 20 moments checked — the busiest 1 in 20 went higher" — *3 of every 4* for the 75th, and so on |

> ⚠️ **Two rows in this table are provenance-dependent.** `blk_read_time` / `blk_write_time` and
> `shared_blks_*` exist at *query* level (from `get_top_queries` / `get_query_details`) **and** at
> *instance* level (from `get_postgresql_metrics`). The translations above apply to the query-level
> figures, which keep their numbers. The instance-level ones are verdict-only — see the next section.

---

## Infrastructure metrics — verdict, not measurement

> 🛑 **HARD GATE.** If the active profile is PLAIN and the response you are drafting includes data
> from `get_system_metrics`, `get_postgresql_metrics`, `get_postgresql_stat_io`, or
> `get_replication_metrics`, read this section end-to-end **before writing the first finding**. The
> line it draws is finer than it looks, and the failure is silent: a response that violates it looks
> perfectly well-written.

A PLAIN-profile user reads a **verdict** about infrastructure where a TECHNICAL-profile user reads a **measurement**. The
reason is not secrecy — it is that a developer cannot act on a host or instance-level number. Their
levers are queries, indexes, transactions, and which database they connect to. A number they cannot
act on is noise that buries the one sentence they *can* act on.

### What this is not

- ❌ **Not access control.** All four tools are still called, for both profiles, in every analysis
  whose batch includes them (`diag`, `io`, `tables`, `maintenance`, `fleet`). Never drop a tool call
  because the profile is PLAIN — the verdict is *derived* from those calls.
- ❌ **Never tell a PLAIN-profile user they lack access, permission, or a licence for this data.** They are
  getting the answer, in the form that is useful to them. *"I can't show you that"* is a forbidden
  sentence; so is *"your profile doesn't allow…"*.
- ❌ **Not a reason to skip the finding.** *"The storage was saturated"* is one of the most important
  things you can tell a developer. Suppress the measurement, keep the diagnosis.
- ✅ **`get_top_queries`, `get_top_tables`, `get_query_details`, `get_workload`,
  `get_blocking_scenarios` are unaffected.** Their numbers are shown in full, as always.

### The three severity ladders

Every verdict comes from the tool's own `context.analysis_guide` thresholds — the same guide the
mandatory reading gate in `SKILL.md` already forces you to read before interpreting `metrics`. **Read
the guide, place the value on its ladder, write the rung.** Never invent a rung from a raw value, and
never soften or sharpen the guide's verdict.

**Ladder 1 — host and instance capacity** (`get_system_metrics` CPU/memory/swap/load,
`get_postgresql_metrics` connections and general pressure):

| Guide verdict | What you write |
|---|---|
| normal / headroom | "the database server had capacity to spare" |
| elevated / busy | "the server was working hard but keeping up" |
| high | "the server was heavily loaded" |
| saturated / critical | "the server ran out of capacity" |

**Ladder 2 — replication** (`get_replication_metrics`). A standby is *behind*, not *loaded*, so the
capacity words don't apply. Call it "the copy database", singular, even when several standbys exist:

| Guide verdict | What you write |
|---|---|
| no lag / within normal | "the copy database was keeping up with the main one" |
| minor / intermittent lag | "the copy database fell slightly behind at times" |
| significant / sustained lag | "the copy database was well behind the main one — reads from it returned stale data" |
| stalled / replay paused | "the copy database stopped keeping up altogether" |
| no replication configured | "this database has no copy — reads always come from the main one" |

The last rung matters: an empty result is a legitimate, complete answer to a stale-reads report (the
staleness is caused by something else) — never render it as an error, a gap, or a shrug.

**Ladder 3 — storage and I/O** (`get_postgresql_stat_io`, the storage side of `get_system_metrics`,
the write/checkpoint side of `get_postgresql_metrics`). This ladder answers the only question a
developer needs from I/O internals: *is this mine to fix?*

| Guide verdict | What you write |
|---|---|
| served from cache / storage idle | "the data was mostly already in memory — the time went into the queries themselves" |
| busy but keeping up | "the storage kept up; the queries are where the time went" |
| storage saturated | "the storage couldn't keep up with what was being asked of it" |
| write / checkpoint pressure | "the database was spending its time writing changes to disk rather than serving your queries" |
| temp spill | "these queries needed more working memory than they had, so they spilled to disk" |

The last two rungs are deliberately **not** pure escalation. Temp spill points back at the query — the
developer can reduce what it sorts, joins, or returns, and `work_mem` itself is a **user-settable**
parameter: the application may raise it for the one statement that spills, with `SET LOCAL work_mem`
inside that transaction on its own connection (hash operations get `work_mem × hash_mem_multiplier`,
2.0 by default since PG 15). Only the instance-wide default is operator-side — see the ownership
table below. Write pressure is worth naming because a developer's write pattern can cause it.

### The provenance rule — which number is legal

**The restriction follows the tool that produced the number, not what the number is about.** This is
the part that gets missed. In a single I/O analysis these sit side by side:

| Number in front of you | Came from | PLAIN |
|---|---|---|
| `shared_blks_read` on a top query | `get_top_queries` | ✅ **shown with its value** — "fetched 2.4 million data blocks outside the database's own memory" |
| `blk_read_time` on a top query | `get_query_details` | ✅ **shown with its value** — "spent 47 seconds waiting on disk" |
| `heap_blks_read` / `idx_blks_read` / `n_dead_tup` on a table | `get_top_tables` / `get_table_details` | ✅ **shown with its value** |
| Buffer cache hit ratio, `blk_read_time`, `checkpoints_req` for the instance | `get_postgresql_metrics` | 🛑 **verdict only** |
| Reads vs hits by backend type, `writebacks`, `extends` | `get_postgresql_stat_io` | 🛑 **verdict only** |
| Host CPU %, memory %, disk latency, `iowait`, filesystem `percent` | `get_system_metrics` | 🛑 **verdict only** |
| Lag seconds, WAL backlog bytes, lag percentiles | `get_replication_metrics` | 🛑 **verdict only** |

Two of those rows are literally "blocks fetched outside the database's memory", and they land on opposite sides. The
difference: the query- and table-level figures are **attributable to something the developer owns** —
this query, this table. The instance- and host-level ones are not.

So the question to ask before writing any number is **not** *"is this jargon?"* but **"which tool
returned it?"** If the answer is one of the four, write the rung instead.

### Banned in PLAIN output — for the four tools only

1. **No numbers or units.** No `91%`, no `14 checkpoints`, no MB/s, no seconds of lag, no bytes of
   backlog, no filesystem percentages, no durations.
2. **No percentiles**, in any form — p50/p95 lag or latency is a precise analysis in the plainest
   possible wording. (The general percentile-code ban in `communication-style-core.md` still applies
   everywhere else; here even the human-readable form is out.)
3. **No field, counter, or GUC names** — `blk_read_time`, `checkpoints_req` / `checkpoints_timed`,
   `buffers_backend`, `wal_fs_used`, `max_connections`, `work_mem`, `autovacuum_vacuum_scale_factor`,
   `replay_lag`, `write_lag`, `diff_wal_replayed`, `wal_replay_paused`, and `pg_stat_io`'s
   `backend_type` / `object` / `context` breakdown with its `writebacks` / `extends` / `evictions` /
   `fsyncs` counters. The names were already banned by the jargon rules; this extends the ban to
   their **values**. One exception, for a name and a value together: the `SET LOCAL work_mem` target
   the temp-spill paragraph above allows — a recommendation sized from the collected values, never
   the values themselves (pre-send checklist, item 1).
4. **No standby identifiers.** A standby's `application_name` or host is operator-side routing
   information. The developer-facing noun is "the copy database".
5. **No charts.** See *Chart labels* below and the pre-chart checklist in `SKILL.md`.

### How the verdict is rendered

The findings section is unchanged in shape — the verdict is simply what goes in it:

```markdown
### 2 — Storage couldn't keep up

The storage couldn't keep up with what was being asked of it.

| Why it matters | What to do |
|---|---|
| Every query touching disk queued behind the ones ahead of it, so response times rose across the board — not just for the slow query above. | Raise this with whoever operates the database server; it is not fixable from the application side. |

> ### Expected gain
> Removes the delay affecting **every query in this window**, including the ones that look healthy.

---
```

Note what the gain block does *not* contain: a number. Infrastructure gains are qualitative here because the numbers behind them are banned — see *Recommendations for infrastructure findings* below.

A **Key points** card carries the verdict as its value, not a number:

- ✅ `Database server | heavily loaded — slowed every query in this window`
- ✅ `Copy database | well behind — reads from it returned stale data`
- ❌ `CPU | 94%`
- ❌ `Replication lag | 47 s`

### Recommendations for infrastructure findings

A developer cannot change a host, an instance-wide GUC, or a replication slot, and there are no infrastructure
numbers in the response to quantify the escalation's gain from. The recommendation rule still applies — it resolves through the
**escalation carve-out** in `communication-style-core.md` → *Recommendations — rationale, expected
gain, impact order*: name who to raise it with, and give a **qualitative** gain tied to the finding.

Two infrastructure findings do have a developer-side action, and it must not be swallowed by the
escalation wording:

- **Stale reads from the copy database** → *read from the main database for the queries that need
  up-to-the-moment data.* That is a connection-string change, entirely in their control.
- **Temp spill** → *reduce what the query sorts, joins, or returns.* Also theirs — and, for the one
  statement that spills, `SET LOCAL work_mem` with its target (the exception under *Banned in PLAIN
  output*, item 3), its gain quantified from the statement's own spill counters.

Give the developer-side action **first** and the escalation second whenever both apply.

### ❌ Forbidden — the exact failures this section prevents

- ❌ "CPU averaged 91% and peaked at 99% during the window." — a measurement, from `get_system_metrics`.
- ❌ "The buffer cache hit ratio was 87%, below the healthy 99% threshold." — measurement *and* a
  field name, from `get_postgresql_metrics`.
- ❌ "The replica was 47 seconds behind, with 1.2 GB of unreplayed changes." — from
  `get_replication_metrics`. Correct: *"the copy database was well behind the main one."*
- ❌ "Reads dominated over hits for client backends in the vacuum context." — `pg_stat_io` internals
  reaching a developer verbatim.
- ❌ "Typical lag was under a second, but the slowest 5% of the window reached 12 seconds." — the
  percentile ban, in its most tempting disguise (already translated into plain words).
- ❌ "I don't have access to the server metrics for your profile." — the tool ran. Give the verdict.
- ❌ Dropping `get_system_metrics` from the `io.md` funnel "because it's not shown anyway" — the
  verdict *"the storage kept up; the queries are where the time went"* comes from that exact call,
  and it is the most actionable sentence in the analysis.
- ❌ Rendering a CPU-over-time chart at rung 2 as a *Key observations* table of the same numbers —
  the ban is on the data reaching the developer, not on the widget.

### Pre-send checklist — run when any of the four tools ran in this response

1. Did the response state, anywhere, a number that came from one of the four tools? → Replace it with
   its ladder rung. **One number is a recommendation, not a measurement, and stays:** the target of a
   developer-side setting sized from collected values — `SET LOCAL work_mem` for the one statement that
   spills (`references/tools.md` → *The two parameter sections*) — keeps its name and its value; the
   collected value it was sized from, and any ratio to it (*"16× the current"*), go.
2. For every number that **stayed**: which tool returned it? If you can't name the tool, you can't
   keep the number — the item-1 recommendation is the one number with no tool to name.
3. Is every infrastructure verdict traceable to a rung of ladder 1, 2, or 3 — read from that tool's
   `analysis_guide`, not invented?
4. Any chart built from the four tools? → Remove it, at either rung. Charts from `get_workload` /
   `get_top_queries` / `get_top_tables` stay.
5. Does every infrastructure recommendation name who to escalate to, with a qualitative gain — and,
   where one exists, lead with the developer-side action?
6. Does the response anywhere imply the user lacks access, permission, or data? → Rewrite; the answer
   is the verdict.

---

## DBA-owned operations — escalate, never instruct

> 🛑 **HARD GATE.** If the active profile is PLAIN and any finding's technically-right fix is a
> maintenance or administration operation, read this section before writing that finding's
> `What to do` cell. This is the **ownership** companion to the **provenance** rule above:
> *Infrastructure metrics — verdict, not measurement* restricts which **numbers** a PLAIN-profile user sees;
> this section restricts which **actions** they are handed. The two are independent — a number being
> legal (dead tuples from `get_top_tables`) does not make the operation that fixes it (a table
> rewrite) theirs to run.

A PLAIN-profile user is never told to run, schedule, or configure a database maintenance or administration
operation — not as a recommendation, not as a ready-to-run command, not as a next-step menu option,
not in a report. The reason is the same as for infrastructure numbers: ownership, not secrecy. Those
operations belong to whoever operates the database, under change control the developer doesn't hold —
handing one over produces either a risky action or a dead end, and it buries the recommendation the
developer *can* act on.

### The ownership line — whose lever is it?

The test is **who runs it**, not how technical it sounds — plenty of developer-owned actions (an
index, a query rewrite) are more technical than *"vacuum the table"*.

| Developer-owned — recommend normally, quantified | DBA-owned — never proposed as the action |
|---|---|
| Rewriting or re-planning a query; reducing what it sorts, joins, or returns | `pg_repack`, `REPACK (CONCURRENTLY)` or any online table/index reorganization |
| Creating or dropping an index, or an extended statistics object (`CREATE STATISTICS`), on a table the application owns — the `ANALYZE` that populates the object is the DBA's, next column | Manual `VACUUM`, `VACUUM FULL`, `CLUSTER`, `REPACK`, `ANALYZE` — including the one that populates a new statistics object |
| Transaction boundaries, batching, retry behaviour, workload scheduling | `REINDEX` in any form; a statistics-target change on a column or on a statistics object (`… SET STATISTICS`), and the `attstattarget` check that precedes one |
| Session settings the application sets on **its own connections** — `lock_timeout`, `statement_timeout`, `idle_in_transaction_session_timeout`, `transaction_timeout` (PG 17+), and `work_mem` scoped to one statement with `SET LOCAL` | Server or per-table configuration: `postgresql.conf` GUCs, `ALTER SYSTEM`, `ALTER TABLE … SET`, autovacuum tuning at any level — a `work_mem` raised for everyone included |
| Which database or connection string the application reads from | Terminating or cancelling sessions |
| | Storage, filesystem, WAL, replication-slot, checkpoint, failover, or host changes |
| | Pinning a query's plan with plan advice (`pg_plan_advice`, `pg_stash_advice`, PostgreSQL 19) |

The session-settings row is the boundary in miniature: `lock_timeout = '3s'` set by the application on
its own connections is developer-owned and recommended in full; the same parameter set as the
instance-wide default is DBA-owned and becomes an escalation.

### What this is not

- ❌ **Not a reason to drop the finding.** The bloat, the stalled cleanup, the lock-holding rebuild —
  the diagnosis is often the most valuable sentence in the response. Suppress the operation, keep the
  diagnosis and its numbers. The provenance rule above decides which numbers are legal; **this rule
  never bans a number**.
- ❌ **Never tell a PLAIN-profile user they lack access, permission, or privileges** to run the operation.
  *"You can't do that"* is as forbidden here as it is for metrics — the answer is the escalation, not
  a refusal.
- ❌ **Not a tool restriction.** Nothing about the tool batch changes; this rule acts only on the
  `What to do` side of the response.
- ✅ **TECHNICAL is unaffected** — they get the operation, its command form, and its cost, as always.

### When a DBA-owned operation is the right fix

1. **State the diagnosis and the application impact**, numbers included wherever the provenance rule
   allows them.
2. **The `What to do` cell is an escalation**, per the ownership carve-out in
   `communication-style-core.md` → *Recommendations — rationale, expected gain, impact order*: name
   *who* (*"whoever operates the database"*, *"your DBA"*), *what to tell them* (the evidence from
   this response), and the *desired outcome* in plain language (*"an assessment of whether reclaiming
   the wasted space is worth doing"*).
3. **Do not name the command, DDL, parameter, or procedure — even inside the escalation.** *"Ask your
   DBA to run `pg_repack`"* still hands over the operation; the DBA needs the evidence, not a command
   relayed through the developer.
4. **The gain quantifies normally** where the shown numbers allow — unlike infrastructure findings,
   these findings usually carry legal numbers (dead rows, table sizes, scan counts), so tie the gain
   to them as usual.
5. **A developer-owned mitigation, where one exists, comes first.** Recurring bloat and churn usually
   have an application-side cause — the update pattern, the delete batching, the job schedule — and
   that row precedes the escalation row.
6. **The next-step menu never carries the operation** — no *"generate a reorganization runbook"*, no
   *"walk me through the cleanup"*. Menu options stay on the developer's side of the line or route to
   further analysis.

### How it renders

```markdown
### 2 — Wasted space in `orders`

`orders` carries 38 M dead rows — wasted space that every large read of the table has to plough through.

| Why it matters | What to do |
|---|---|
| The nightly reporting queries read the whole table, wasted space included, so they run longer and push useful data out of memory. | Change the batch job that rewrites nearly every row each night to touch only the rows that changed — that write pattern is what creates the wasted space faster than the automatic cleanup can reclaim it. |
| The space already wasted won't come back on its own at this churn rate. | Send these measurements to whoever operates the database and ask them to assess whether reclaiming the space is worthwhile — that reorganization is their call and their tooling. |

> ### Expected gain
> Fixing the write pattern stops the waste growing; if the operator reclaims the existing space, the reporting queries stop reading the **~40% of the table** that is currently dead rows.

---
```

Note the shape: the diagnosis keeps its numbers, the developer-owned change leads, the escalation
carries evidence and outcome but no tool name, and the gain is quantified from the legal numbers.

### ❌ Forbidden — the exact failures this section prevents

- ❌ "Run `pg_repack` on `orders` to reclaim the space." — the defining failure.
- ❌ "Ask your DBA to run `pg_repack` on `orders`." — the command travelled anyway; describe the
  outcome, not the tool.
- ❌ "Set `autovacuum_vacuum_scale_factor = 0.02` on this table." — per-table configuration is
  DBA-owned (and the GUC name is banned vocabulary besides).
- ❌ "Manually run the background cleanup process now." — **a DBA operation in plain language is
  still a DBA operation.** The translation tables change vocabulary, never ownership.
- ❌ A next-step option offering the operation: *"Generate a step-by-step reorganization runbook"*.
- ❌ Dropping the bloat finding because its fix isn't developer-owned — the diagnosis stays.

### Pre-send scan — run on every PLAIN response that carries findings

1. Scan every `What to do` cell, gain block, next-step option, and report recommendation for a
   DBA-owned operation — named **or paraphrased**.
2. If one appears: keep the diagnosis and its numbers; replace the action with the developer-owned
   mitigation (first, when one exists) and the escalation.
3. Check the escalation names who to go to and carries the evidence and desired outcome — and no
   command, DDL, or parameter name.

---

## Examples of correct PLAIN output — chat

✅ The findings of a whole analysis, as the numbered sections chat uses:

```markdown
### 1 — Repeated full scan on `orders`

One query runs far more often than the others, takes a long time on each call, and is 40% of all database time in this window.

| Why it matters | What to do |
|---|---|
| This is likely causing the slow response times your users are seeing. | Add an index on the `user_id` column of the `orders` table — the query filters on it and today reads all ~4 million rows on every one of its 12,000 calls. It costs one more index to keep up to date on a table that is written often. |

> ### Expected gain
> Per-call time should fall **from seconds to milliseconds**, and most of the **40% share** should disappear. Re-run this window afterwards to confirm it has dropped off the top list.

---

### 2 — Queries queuing on `orders`

Several queries are waiting for each other to release locks on the `orders` table.

| Why it matters | What to do |
|---|---|
| Requests queue up behind them and time out. | Move the work that doesn't touch `orders` outside that transaction — the lock is held for the whole transaction, so today it stays taken while unrelated calls run. |

> ### Expected gain
> Hold time drops **from ~2 seconds to a few milliseconds**, clearing most of the queue behind it.

---
```

Every line obeys the same vocabulary rules as prose: plain language, no wait-event codes, no raw field names, no opaque identifiers, and a rounded number rather than a float with a decimal tail. Note the gains descend from section 1 to section 2 — that is the ordering claim being evidenced.

✅ A single-finding analysis still uses the section shape — one section, every element, gain block and closing rule included. Don't drop to a bare paragraph because there is only one finding.

## Examples of forbidden PLAIN output — chat

- ❌ "The `LWLock:BufferMapping` wait event is elevated at the 95th percentile."
- ❌ "Consider tuning `work_mem` and `effective_cache_size`."
- ❌ Showing raw metric field names from the API response.
- ❌ **Omitting the closing `---`, or putting it directly under the gain block with no blank line.** Without the rule the findings run together; without the blank line above it the gain block's last line is silently promoted to a heading. Both are visible in the rendered response and neither is cosmetic.
- ❌ **Flattening the whole findings set into one table** — `# | What happened | Why it matters | What to do | Expected gain`, or any other column set that swallows the numbered sections. The table lives *inside* a finding, with exactly two columns; it does not replace the per-finding `### <N> — <label>` heading, the observation above it, or the gain block below it. The gain needs a block, not a cell.
- ❌ Writing the findings as loose paragraphs because there is only one of them, or because the analysis felt "too small" for the full shape. One finding is one complete section, gain block included.
- ❌ **Keeping a `**What is happening**` label** above the observation. The label is retired on both surfaces: the observation goes directly under the title, unlabelled.
- ❌ Putting `Finding` in the **chat** heading (`### Finding 1 — …`). Chat headings are the bare number; only the report card carries the word.
- ❌ Numbering in the order the tools returned rather than **most impactful first** — the numbering is what lets the user say *"tell me more about 2"*, and it must match the report's card numbers for the same analysis.
- ❌ **Omitting the `Expected gain` block**, leaving it out of a section that carries an action, folding it into the last `✅` bullet, writing it as a plain bold line instead of a blockquote, or collapsing all the gains into one block at the end of the response. Every finding closes with its own block — including a finding with nothing to act on, whose block says what it recovers with.
- ❌ Splitting one finding across two sections (action in one, justification in the next). One finding, one section; each bullet self-contained.
- ❌ Packing a raw wait-event code, field name, or `query_md5_id` into a heading or a gain block on the grounds that "it's a label, not prose" — every translation rule in this file applies line by line.
- ❌ A bare recommendation with no reason and no expected benefit — *"Add an index on `orders(user_id)`."*, *"Batch those deletes."*, *"Shorten your transactions."* The reader is being asked to change production; they get to know why and what they gain. (A maintenance command like *"vacuum that table"* fails for a deeper reason than bareness — see *DBA-owned operations — escalate, never instruct* above.)
- ❌ A hand-waving benefit — *"this should make it faster"*, *"performance will improve"*, *"this is best practice"*. Tie the gain to a number already in the response, bound it (*"at most the 22% this query represents"*), or say what to measure after the change. Never invent a figure.
- ❌ "WALWrite was 21%, WalSync was 8%, DataFileRead was 7.9%." — raw wait-event names leaking into narrative.

**In the HTML report**, these are the additional failures: renaming, reordering or icon-prefixing the three labels (*Why it matters* / *What to do* / *Expected gain*), merging a label and its content onto one line, omitting the `Finding <N> — ` prefix from a card title (the report *does* carry it — that is the one place the word belongs), using a full observation sentence where the card wants a 3–5 word label, or writing a single-point finding as bare prose instead of a one-row table.

---

## Chart labels (PLAIN profile)

Charts are part of the response, not raw data dumps. Every label, legend entry, title, axis name, tooltip, and card header goes through the same translation rules as prose — **no exceptions**. In practice this means:

- **Legends and pie/donut slices**: use the plain equivalent from the wait-event table above. Never label a slice `WALWrite (LWLock) 21.4%` — the correct label is `Writing transaction logs 21%`.
- **Horizontal bar charts of top queries**: label each bar with a short SQL snippet (see *Technical identifier suppression* in `communication-style-core.md`), not with `query_md5_id`, `queryid`, or any other opaque identifier. This applies to every entity in a chart — queries, plans, sessions, backends — none of their raw IDs may appear as a label, tooltip, or axis value. The axis is "Share of database activity (%)" or "Total time (ms)", not `global_impact_percent` or `total_time`.
- **Time-series**: the Y-axis is a plain description ("Active queries at once", "CPU %", "Disk reads per second"), not the raw metric name.
- **Card / KPI labels**: "Peak concurrency" is fine; `max active sessions` or `p99 avg` is not.
- **Numeric values**: round every displayed number (integers for counts, 1 decimal for percentages). The raw API often returns floats with long decimal tails — these must never appear in a chart. The rounding applies to what the chart *prints* (labels, tooltips, ticks): a chart series keeps its exact values, and a session count follows *Session counts* in `communication-style-core.md`.
- **No chart at all from the four infrastructure tools** (`get_system_metrics`, `get_postgresql_metrics`, `get_postgresql_stat_io`, `get_replication_metrics`) — see *Infrastructure metrics — verdict, not measurement* above. This one isn't a labelling problem: translating the axis of a host-CPU line to *"CPU %"* doesn't make it acceptable, because the *data* is the precise analysis. Drop the chart and let the verdict carry the finding. Charts from `get_workload` / `get_top_queries` / `get_top_tables` / `get_query_details` / `get_blocking_scenarios` are unaffected, and there is more room for them under the 4-chart cap.

If you find yourself about to write a chart label that contains any raw wait-event code, raw metric field name, or opaque identifier, stop, discard the chart, and re-author the labels from scratch using the translation tables above. Patching individual labels after the fact is not reliable — the whole chart structure is usually built around raw field names.

---

## Known failure mode — raw wait-event labels leaking into PLAIN charts

This failure has happened enough times to warrant an explicit warning. The pattern:

1. Skill loads, token validated, profile = PLAIN, `get_workload` called.
2. Response contains `load_by_wait_event` entries like `{"wait_event": "WALWrite", "wait_event_type": "LWLock", "global_impact_percent": 21.4}`.
3. A donut chart is built by iterating over the response and using `wait_event` + `wait_event_type` as labels.
4. The chart renders with slices labelled `WALWrite (LWLock) 21.4%`, `WalSync (IO) 8.2%`, `DataFileRead (IO) 7.9%`, `Lock: transactionid 4.2%`, etc.
5. The prose around the chart is also contaminated with "WALWrite LWLock" and "transactionid lock".

**This is a hard violation of the PLAIN profile.** The chart legend is the user-facing surface — raw field names there are identical to raw field names in prose.

**What correct output looks like for the same data:**

- Donut slices: *"Actively running (CPU) 48%"*, *"Writing transaction logs 21%"*, *"Making sure transaction logs are on disk 8%"*, *"Reading data not in the database's memory 8%"*, *"Waiting for a table lock 5%"*, *"Waiting for another transaction 4%"*, *"Other 6%"*.
- Prose: *"About half the time the database was actively doing work; most of the rest was spent writing transaction logs and fetching data that wasn't in the database's memory."* — no `LWLock`, no `WALWrite`, no `transactionid` anywhere.

**Prevention checklist**, in order:
1. Did the profile resolve to PLAIN? → This file must be loaded before the first response.
2. Am I about to build a chart from `get_workload` / `get_top_queries` / `get_blocking_scenarios` / `get_top_tables` output? → Use the translation tables above to author each label; do **not** template strings from `wait_event`, `wait_event_type`, `query_md5_id`, `plan_id`, `backend_pid`, or any other raw/opaque field. See *Technical identifier suppression* in `communication-style-core.md` — the ID rule applies to both profiles.
3. Before `show_widget` fires: run a forbidden-terms scan against every label, legend entry, title, and tooltip.
4. If any term matches, discard the chart and re-author the labels. Patching individual strings while leaving others raw is how this failure recurs.
