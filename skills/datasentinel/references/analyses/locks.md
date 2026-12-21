# Lock-contention analysis

Windowed deep-dive into **lock contention** on one instance — who blocked whom, on which objects, holding which locks, for how long, and which queries and sessions were responsible. *"What was blocking last night?"*, *"who held the lock on `orders` at 14:20?"*, *"why were sessions stuck around 2am?"*, *"we had a deadlock storm — what happened?"*.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user asks about **blocking, locks, stuck/hanging sessions, or deadlocks** over a **past window**.
- A `workload.md` analysis classified the window as **lock-bound** (`Lock:*` / `LWLock:LockManager` dominant — the lock manager is the *only* LWLock that belongs here; the WAL-path LWLocks route to `wal.md`, `BufferMapping` / `BufferIO` to `io.md` and `BufferContent` (the `Buffer` content-lock events on PostgreSQL 19) to hot-page contention (`query.md` / `tables.md`), see `references/tools.md` → *Wait-event names — spelling by version*) and the user wants to drill into it. This is the most common entry point — you already have the `get_workload` result; reuse it and skip the gate in step 3.
- A `diag.md` triage localized the fault to lock contention and handed off here.

If the user asks about blocking **right now**, that's `get_current_blocking_sessions` (the `current-blocking` command) or `real-time.md` — live snapshot, no window. If the request is general slowness with no lock angle, stay on `workload.md`; it routes here only if lock waits actually dominate.

## The funnel

**Confirm → reconstruct → attribute.**

1. **`get_workload`** — *confirm*. What share of session time went to lock waits, which lock events (`Lock:relation`, `Lock:tuple`, `Lock:transactionid`, `Lock:extend`, `LWLock:LockManager`), and when in the window it happened. This is the gate; if lock waits are minor, stop here. It is also the **only** historical view of row-level contention: `Lock:transactionid` / `Lock:tuple` shares are read here, because step 2 never records them (see *What `get_blocking_scenarios` really carries*).
2. **`get_blocking_scenarios`** — *reconstruct*. The spine of the analysis: the blocking scenarios in the window — holders, blocked sessions, the locks held and the locks waited on. Rebuild the **chains** (root blocker → intermediate → victims) and the objects they fought over.
3. **`get_query_details`** on the root blocker's and the worst victim's queries — *attribute*. What the holding statement was doing (or *not* doing — an idle-in-transaction holder runs nothing while it blocks), what the victims were trying to do, per-query wait breakdown. The holder's `query_md5_id` is its **last** statement, not necessarily the one that took the lock: locks are held to transaction end, so in a multi-statement transaction the lock may come from an earlier statement the tool never shows. The attribution is certain only for a single-statement transaction or for DDL (utility statements are captured because `track_utility` is on by default); otherwise say *"the holder's last statement was …"*, not *"the holder locked the table with …"*.

Support when needed: `get_postgresql_metrics` (deadlock counts, long-transaction / idle-in-transaction signals); `get_current_blocking_sessions` **only if** `real_time_access = true` *and* the user says the problem is still happening. **The lock-related settings are not in the collected parameter set**: `lock_timeout`, `statement_timeout`, `idle_in_transaction_session_timeout`, `transaction_timeout`, `deadlock_timeout` and `log_lock_waits` belong to `pg_settings` categories the agent does not collect (`references/tools.md` → *Fields that are not what their name suggests*, the *collected parameters* row), so their current values are **asked for**, never read from the response and never assumed to be the defaults.

## What `get_blocking_scenarios` really carries (read before interpreting)

The historical tool returns several documented keys that its queries never populate. Each row still
carries them, at `0` or `''`, so they look like real values:

- **Holders (`blocking_sessions`)**: `query`, `query_start`, `query_age`, `duration`, `level`, `blocked`
  and `client_hostname` are always empty. Identify the statement through `query_md5_id` and
  `get_query_details`, size the impact by counting the `blocked_sessions` rows that share the `lock_id`,
  and read the blocked count inside `message` only as text.
- **Waiters (`blocked_sessions`)**: `query` is stripped by the agent; `query_age`, `level`, `xact_start`
  and `query_start` are real, so waiting time comes from there — as an **upper bound**. `query_age` is
  the age of the statement, and the statement may have run for a while before it hit the lock, so write
  *"waiting up to N s"*, never *"waited N s"*. (The true wait start, `pg_locks.waitstart` on PG 14+, is
  not collected.)
- **Locks (`blocking_locks`, `pending_locks`)**: `pid`, `granted`, `page`, `tuple`, the virtual and
  transaction ids are never populated, and `count` is meaningless. Only relation-level locks are stored,
  so `transactionid` and `tuple` waits, the normal shape of row-level write conflicts, are recorded **unevenly**: the collector's lock query keeps only locks whose `pg_locks.database` is set, which drops `transactionid` and `virtualxid` (the `CREATE INDEX CONCURRENTLY` wait) but keeps `tuple`, `page`, `extend` and advisory locks, while its session query pairs waiters and holders over **every** lock type. So the **first** waiter on a row (`transactionid`) has no lock row, the **further** waiters (`tuple`) do appear in `pending_locks` with their relation, and the holder and blocked sessions of every chain are recorded:
  say what the recorded rows show — a `tuple` row is a hot-row pile-up, a session pair with no lock row is a `transactionid` or `virtualxid` wait — never that no row-level contention occurred. The
  historical evidence of a hot-row pile-up is the `Lock:transactionid` / `Lock:tuple` share in
  `get_workload` (step 1); the chain's lock rows are visible only live, in `get_current_blocking_sessions`; its sessions are here.
  Rows are keyed by `lock_id`, not by pid, and `pending_locks` is a **single snapshot taken at the
  holder's `detection_time`** — which can predate the window when the holder was first seen before
  `from_time`, so a scenario can carry waiters the window never contained.
- **Sampling**: a holder is recorded only once it has blocked for the lock-monitoring delay (30 s by
  default), and the scan runs **once a minute**, so a block has to survive the delay *and* be standing
  at a scan: anything under ~90 s can be missed entirely. An empty result means nothing lasted that
  long at a scan, not that the window was clean. For anything shorter, use
  `get_current_blocking_sessions`, which carries the full row.

## How to read lock contention (read before interpreting)

- **Find the root blocker, not the loudest victim.** In a chain A ← B ← C, B both blocks and is blocked — the fix target is A. Always collapse chains to their root before naming a culprit.
- **Idle-in-transaction holders are the classic root cause.** A session holding locks while executing nothing (application forgot to commit, human in a psql session) blocks everyone at zero cost to itself. Call it out explicitly — the fix is application-side (commit promptly, set `idle_in_transaction_session_timeout`), not query tuning.
- **Lock type tells the story.** `Lock:relation` at ACCESS EXCLUSIVE → DDL colliding with traffic — `ALTER TABLE`, `DROP`, `TRUNCATE`, `VACUUM FULL`, `CLUSTER`, a `REPACK` (PostgreSQL 19 or later; with `CONCURRENTLY`, only for its final swap), a non-`CONCURRENTLY` `REINDEX`, a non-`CONCURRENTLY` `REFRESH MATERIALIZED VIEW`, or an unqualified `LOCK` (a plain `CREATE INDEX` takes only `SHARE`: reads continue, writes queue); `Lock:transactionid` → the **first** waiter on a row, queued behind the transaction that holds it (also the shape of a foreign-key `FOR KEY SHARE` wait; `CREATE INDEX CONCURRENTLY` waiting out older transactions is `Lock:virtualxid`, whose lock rows are likewise absent from `get_blocking_scenarios` while its sessions are recorded); `Lock:tuple` → the **further** waiters queued behind that first one, the signature of a hot-row pile-up (these *do* appear as `tuple` rows in `get_blocking_scenarios`' `pending_locks`, unlike the first waiter's `transactionid` lock); `Lock:extend` → concurrent writers (`INSERT`, `COPY`, `UPDATE` — not only bulk loads) fighting to extend the same relation; `LWLock:LockManager` → not a blocking chain at all, but **fast-path overflow** under concurrency: a backend that holds more relation locks than its fast-path slots (16 per backend before PostgreSQL 18; on 18 they scale with `max_locks_per_transaction`, 64 at the default; on 19 the documentation gives no relation, so quote no slot count) — a partitioned table scanned without pruning, a table with many indexes, a join across many relations) falls back to the shared lock table, and every such backend contends there. `get_blocking_scenarios` is **empty** for it by nature — read the partition and index counts of the hot statements instead. **After an upgrade to PostgreSQL 19**, `max_locks_per_transaction` defaults to 128 and is counted differently: a value set explicitly and kept unchanged from an older major gives the shared lock table half its former capacity and must be doubled (an instance on the default needs nothing). It takes effect at server start and is not collected, so ask for it — and it sizes the lock table, it is not the fix for fast-path overflow.
- **Head-of-line blocking — the root blocker can hold only a weak lock.** A long `SELECT` holds ACCESS SHARE; an `ALTER TABLE` queues behind it for ACCESS EXCLUSIVE; and from then on **every** later statement on the table — `SELECT` and `UPDATE` alike — queues behind the `ALTER`, because PostgreSQL grants locks in queue order and will not let a new request jump a waiting conflicting one. The chain reads *reader ← DDL ← everyone*, and the fix target is the reader (or a `lock_timeout` on the DDL), not the DDL alone. Say so when a root blocker's lock mode looks too weak to explain the queue.
- **Deadlocks are not blocking.** A deadlock is *resolved automatically*: after `deadlock_timeout` (1 s by default) the detector aborts **one transaction** with error `40P01`; the session survives, and the application is expected to retry. Blocking persists until the holder releases. Deadlock counts come from `get_postgresql_metrics`; chains come from `get_blocking_scenarios`. Report them as different findings.
- **Cancel or terminate — what actually releases a holder.** `pg_cancel_backend` stops a **running** statement with an error, and the error aborts the whole transaction: in autocommit it is rolled back; inside a transaction block the session drops to `idle in transaction (aborted)` — its locks and its snapshot are **released at that moment**, and only the connection stays open until the client rolls back (a cancel that lands inside a savepoint aborts only the subtransaction, so locks taken before the savepoint stay until the client rolls back). An idle-in-transaction holder has no running statement, so a cancel does nothing to it — the function still returns `true`, which only says the signal was sent. Only `pg_terminate_backend`, which ends the session and rolls its transaction back, releases that holder. So: **cancel first** for an **active** blocker, whatever its transaction shape; **terminate** for an idle-in-transaction holder, or when a cancel did not clear the chain (a statement that is not checking for interrupts, or a savepoint that kept the earlier locks). An `idle in transaction (aborted)` session holds no locks: it is never the holder, only a used connection slot. On a TECHNICAL-profile user's instance the `Action` cell names which of the two, the pid and the cost (a terminate drops the application's connection and its uncommitted work), framed as the operator's call rather than an instruction to run it now — and it is never a PLAIN action (`references/communication-style-plain.md`, the ownership table).
- **Duration × width = impact.** A 30-second chain with 40 waiters is an incident; a 2-second chain with one waiter is noise. Rank scenarios by (hold duration × number of blocked sessions), not by lock type exoticism. In the historical tool neither figure is a field: take the width from the count of `blocked_sessions` rows sharing a `lock_id`, and the duration from the waiters' `query_age`, read as an upper bound (the holder's `detection_time` marks when the scan first saw it, which is itself up to a minute after the block began).
- **The per-tool `analysis_guide` wins** over the heuristics above when they conflict — `SKILL.md` → *Interpreting analytics responses*.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known.

2. **Clarify the time window.** The standard rule — `SKILL.md` → *Step 3 — Choose an instance*, *Time window check* — applies unchanged. **No tool call until the window is confirmed** — given now, or inherited from this session's last confirmed window when the request continues that analysis, which counts as confirmed and is not re-asked (`SKILL.md` → *Time window check*).

3. **Gate — fire `get_workload` first, on its own** (skip if arriving from a workload analysis in this session — reuse that result). Confirm lock waits matter and note *when* they spike.
   - **Lock waits minor / absent** → stop. Say the window wasn't lock-bound, name what *did* dominate, offer `workload.md`. Exception: if the user asked specifically about a deadlock, continue — deadlocks can matter without a big lock-wait footprint (step 5 covers them).

4. **Fire `get_blocking_scenarios`** for the same window (with `get_query_details` for known offenders and/or `get_postgresql_metrics` in the same parallel batch when you already know you'll need them, cap 5). Reconstruct the chains: root blockers, victims per chain, objects, lock modes, durations.

5. **Attribute.** `get_query_details` on the root blocker's query and the worst victim's query (reuse `query_md5_id` from the scenarios / top-query data — never show the raw id, per the suppression rules). For deadlock questions, read the deadlock counters from `get_postgresql_metrics`; the relevant timeouts (`deadlock_timeout`, `lock_timeout`, `log_lock_waits`) are **not** in its collected parameter set — ask the user for the values in effect before reasoning about them.

6. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**. Omit sections with nothing meaningful.

   ```markdown
   ## Lock-contention analysis — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory
   rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Contention verdict
   Share of session time on lock waits, number of distinct blocking scenarios, worst chain
   (duration × waiters). The one-line answer.

   ### Blocking chains
   Per significant scenario: root blocker (user/app, what it was running or idle-in-transaction),
   the victims, the object and lock mode, how long it held. Chains collapsed to root.

   ### Hot objects
   Which tables/indexes the contention concentrated on, and the lock modes involved.

   ### Offenders & victims (queries)
   The root blocker's statement and the top victims — what they do. The root blocker's SQL, and the
   representative victim's, render **verbatim in ```sql code blocks** when they fit the length gate
   (*Showing the query and the plan*, `references/communication-style-core.md`) — this is the pair the
   whole episode turns on, and the reader should see both. The remaining victims stay short handles,
   per the identifier-suppression rule.

   ### Deadlocks  *(only when deadlocks occurred or were asked about)*
   Count, and the relevant timeout settings in effect — as the user reported them, flagged as
   *not confirmed* when they were not asked.
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: a blocking chain stays a bulleted timeline where the analysis calls for one (the sequential-events carve-out in the core file), but its conclusion is a findings section. Translate the jargon in every line: *idle-in-transaction* → *"a session that opened a transaction and went silent without committing"*, `Lock:relation` → *"waiting to use a whole table that another session has locked"* (the waiter needs any mode the holder's lock conflicts with — never *"waiting for exclusive access"*, which inverts who holds what), `Lock:tuple` → *"two operations fighting over the same rows"*, *ACCESS EXCLUSIVE* → *"a lock that shuts out all other access"*. TECHNICAL keeps the raw lock modes and event names.

7. **Offer next steps** — 2–4 options tied to what the chains showed:
   - Drill into the root blocker's query (`query.md`) — plan, history, whether it regressed.
   - If idle-in-transaction → suggest reviewing application commit behaviour / `idle_in_transaction_session_timeout` (or `transaction_timeout` on PG 17+, which also caps a transaction that keeps running statements). The current value is **not** in the collected parameters — ask for it before proposing a change.
   - If DDL collision → suggest scheduling migrations off-peak or using lock-timeout-guarded DDL (a `lock_timeout` of a couple of seconds at most, set on the migration's own session — `SET LOCAL lock_timeout` in the transaction that runs the DDL (plain `SET` plus a `RESET` afterwards when the statement cannot run in a transaction block, since a plain `SET` outlives the transaction and would cap the next migration on the same connection), never instance-wide — with a retry when it fires, so a blocked `ALTER` gives up instead of queueing every later statement behind it), and `log_lock_waits = on` so the next episode leaves a log trail (value to ask for, not read; it is the default from PostgreSQL 19, so on 19 the question is whether it was turned off).
   - If the problem may be ongoing and `real_time_access = true` → a live blocking check.
   Both standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*).

## Charts

Charts sit in block 3 of the Response stack (after the Key points widget, before the textual summary — see `SKILL.md`). **Don't emit a chart `show_widget` call before the Key points widget.** Convey:

- **Blocking chains as a dependency diagram** (blocker → victim) — this is the one chart type named explicitly in `SKILL.md`'s chart table; use it whenever blocking is present.
- Lock-wait session load over the window (from `get_workload`) — when the contention happened.
- Hot objects by time blocked or waiters (bar).

Lock waits colour **red** per the categorical wait-class palette (see *Design rules → 4a* in `references/visualization.md`). Cap at 4 charts.

## Full response stack — worked example (TECHNICAL, charts on)

```
1. ## Lock-contention analysis — pg-crm-3330@:9342, 02:00–03:00 local

2. show_widget call — Key points metric cards (single call, 4 cards):
     "Lock waits — 41% of session time — Lock:relation dominant"
     "Worst chain — 1 root blocker, 23 waiters — held up to 9m"
     "Root blocker — idle-in-transaction session (app: billing-worker)"
     "Hot object — orders — ACCESS EXCLUSIVE vs UPDATE traffic"
   ↑ Block 2. First widget call. MUST precede any chart.

3. show_widget — Dependency diagram: root blocker → 23 victims on orders
4. show_widget — Area: lock-wait session load over the window (spike 02:12–02:21)
5. show_widget — Bar: hot objects by blocked time
   ↑ Block 3. Up to 4 charts.

6. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

7. ### Contention verdict
   41% of session time on lock waits, concentrated in one scenario of up to 9 minutes at 02:12.

8. ### Blocking chains
   Table (Root blocker, Victims, Lock mode, Held) — four columns. The two handles are the
   blocker/blocked pair the width pass allows, the lock mode is a short token, `Held` a
   duration written as an upper bound ("up to 9m" — the waiters' statement age, not a measured wait). The object is **not** a column: name it in the one-line lead above the table when
   every chain is on the same relation, otherwise inside the Victims cell after the handle
   (`… · on orders`) — the two handles already spend the identifier budget. See *Every table
   goes through a width pass* in `references/communication-style-core.md`.

9. ### Hot objects
   All significant contention on orders; ALTER TABLE colliding with UPDATE traffic.

10. ### Offenders & victims (queries)
    Root: ALTER TABLE orders ADD COLUMN … left uncommitted in a transaction;
    victims: the order-update statements.

11. **What would you like to do next?**
```

For PLAIN profile, replace step 6 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. Blocks 1–3 and the closing menu are unchanged in shape.

## Full response stack — charts off

```
1. ## Lock-contention analysis — pg-crm-3330@:9342, 02:00–03:00 local

2. ### Key points
   | Metric       | Value                                            |
   |--------------|--------------------------------------------------|
   | Lock waits   | 41% of session time — whole-table locks dominant |
   | Worst chain  | 1 root blocker, 23 waiters — held up to 9m       |
   | Root blocker | idle-in-transaction session (app: billing-worker)|
   | Hot object   | orders — DDL colliding with update traffic       |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### Contention verdict
   One or two sentences.

5. Scaffold sections (### Blocking chains, ### Hot objects, ### Offenders & victims).
   The chain table stands in for the dependency diagram; where other charts would
   have sat, embed inline `### Key observations` fallback tables (see Chart
   fallback in `SKILL.md`).

6. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*).
