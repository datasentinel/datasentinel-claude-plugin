# Monitoring annotations analysis

Investigation of the Datasentinel monitoring stack's *own* event stream — *"why is there a gap in the metrics?"*, *"is monitoring healthy on this instance?"*, *"what broke collection last night?"*, *"why does the same error keep repeating?"*. Annotations are written by the Datasentinel **agents**, not by PostgreSQL — they describe the health of the monitoring pipeline, not the health of the database.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user asks why metrics are **missing, flatlined, or dropped to zero** over a period.
- The user asks whether **monitoring itself is healthy / working** on an instance or across the fleet.
- The user asks about **agent errors, collection failures, query timeouts, connection problems**, or repeating monitoring errors.
- A `workload.md` or `real-time.md` analysis came back suspiciously **empty or partial** and you need to tell whether it was a genuinely idle database or a monitoring incident (this is the most common entry point — see step 4 of `workload.md`).

If the user is asking about database *activity* — waits, queries, load, blocking — use `workload.md` (past window) or `real-time.md` (now) instead. Annotations explain the **monitoring**, not the **database**.

## How annotations work (read before interpreting)

The agents emit two complementary kinds of annotation:

- **Lifecycle / informational** — *monitoring started*, *agent reconnected*, *instance discovered*, *configuration applied*. A "monitoring started" event is written **every time an agent (re)starts monitoring an instance**.
- **Error** — *collection failure*, *agent timeout*, *query timeout*, *connection refused*, *permission denied*. Written when something breaks the monitoring of an instance.

The single most important behaviour to understand:

> **When monitoring breaks, the agent logs the error and then retries roughly every 2 minutes.** Each failed retry writes the *same* error message again. So an error that repeats at a ~2-minute cadence is **not** many separate incidents — it is **one** unresolved problem with an agent stuck in a restart loop. The repetition is the agent trying and failing to come back, not the database failing over and over.

Consequences for interpretation:

- **Count the repeats, don't list them.** Twenty identical *connection refused* lines two minutes apart = one outage lasting ~40 minutes, not twenty events. Report it as one incident with a count and a span.
- **Span ≈ (number of repeats) × 2 min.** Use the first and last occurrence timestamps for the precise duration; the cadence just confirms it's a restart loop.
- **An error followed by a *monitoring started* / *reconnected* event = recovery.** The gap in the metrics covers the interval between the first error and the recovery event; collection resumed afterwards.
- **An error series that runs to the end of the window with no recovery event = monitoring still broken** at the end of the period. Flag this prominently — the user's most recent data for that instance is missing.
- **A lone "monitoring started" with no errors = clean.** Routine; only worth mentioning if the user asked about monitoring health explicitly.

**Result cap — the most recent 50 per instance.** `get_annotations` returns only the **50 newest annotations per instance** (ordered newest-first), so a window with thousands of events isn't dumped in full. Because a broken agent writes a fresh error every 2 minutes, 50 rows can be consumed by a single ~100-minute restart loop. Treat a count of **exactly 50** for an instance as **truncated**: there are almost certainly older events you can't see, so the earliest visible row is *not* necessarily where the incident began. To find the true start of a long-running incident, re-query a **narrower, earlier sub-window** and walk backwards. When fetching fleet-wide (empty `filters`), the cap is per instance — up to 50 rows each.

**Timestamps are UTC.** Each annotation's `time` is an ISO 8601 **UTC** timestamp, unlike the window arguments and every other tool's axis, which are local time unless `utc_time = true` was passed. Convert before placing an annotation beside a metric gap or on a timeline: an incident that looks an hour (or several) off from the gap it should explain is almost always this conversion, not a second incident.

**Quick status check before the history — `last_collection_time`.** The `get_instances` tool returns a `last_collection_time` per instance: the timestamp of the most recent successful metric collection. It is the **fastest single indicator of monitoring status** — *is collection alive right now?* — and it complements the annotation stream, which is the *history* of what broke and when. Read it this way:

- `last_collection_time` close to *now* (within the normal collection interval) → the **last collection succeeded**, so monitoring is at least partly alive now. It does not by itself say that earlier errors have recovered in full: a *partial degradation* (some collectors timing out while others keep writing — the last row of the signature table below) keeps `last_collection_time` fresh throughout. Read the annotation stream before calling the window clean.
- `last_collection_time` well behind *now* (minutes-to-hours stale) → collection has **stopped**. The agent may be in, or stuck after, a restart loop — but a stale value is equally what a **dead agent process**, a stopped dispatcher (agentless instances) or a host that went away produces, and in those cases the annotation stream simply *ends* with no error loop at all. The gap between `last_collection_time` and now is roughly **how long monitoring has been down**; the annotations say which of the two shapes it is.

Use `last_collection_time` as the triage signal (is it broken, and since roughly when), then use `get_annotations` for the diagnosis (*why* it broke and the exact start). When you reach this analysis having already called `get_instances`, you usually have `last_collection_time` in hand — lead with it.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known. Annotations can also be fetched **fleet-wide** with empty `filters` (`[]`) — do this when the user asks a broad *"is monitoring healthy everywhere?"* question rather than naming one instance. This is one of the **two documented exceptions** to the single-instance `filters` rule (the other is `get_workload_summary`); the exception, and the fact that it is skill policy rather than a server constraint, live in `references/tools.md` → *Shared required parameters* — don't extend it to any other tool from here.

   **Read `last_collection_time` first.** If you called `get_instances` to pick the instance (or already have its inventory row), check its `last_collection_time` before anything else — a value stale relative to *now* already tells you collection has stopped and roughly for how long, before you read a single annotation (see *Quick status check* above). For a fleet-wide health question, scan `last_collection_time` across all instances to spot which ones are behind, then pull annotations for those.

2. **Clarify the time window.** The standard rule — `SKILL.md` → *Step 3 — Choose an instance*, *Time window check* — applies unchanged. **Exception — follow-up mode:** when this analysis is triggered to explain a gap found in another analysis already in this session, **reuse that analysis's window** and don't re-ask.

   **No tool call until the window is known** (confirmed by the user, or inherited from the triggering analysis).

3. **Call `get_annotations`** for the window and instance(s). One call — there's no mandatory batch for this analysis. (If you arrived here from a metric gap, you may already have the metric tool's response in hand; don't re-fetch it.) The tool returns at most the **50 most recent annotations per instance**, newest-first (see *Result cap* above) — keep this in mind when a busy instance hits the ceiling. It follows the reading gate like every analytics tool: read its `context` — `sections`, then `analysis_guide` — before the events in `metrics`, and classify in step 5 by those rules (see *Interpreting analytics responses* in `SKILL.md`).

4. **If the result is empty**, no monitoring events were recorded for the window — monitoring most likely ran cleanly with no incidents. Say so in one line. Then decide what *empty metrics* mean, because an empty annotation stream is **not** proof that collection ran — a dead agent writes neither metrics nor annotations:
   - Empty annotations + **present** metrics → healthy collection.
   - Empty annotations + **empty** metrics → call it a **genuinely idle database only when all three hold**: `last_collection_time` falls inside or after the window (the agent was collecting), the per-instance metric tools (`get_postgresql_metrics`, `get_system_metrics`) returned rows for the window, and only the session-sampling tool (`get_workload`) came back empty — sampled load is the one thing an idle database legitimately has none of. If any of the three fails, the verdict is **"collection unverified for this window"**: say what is missing and don't present the silence as a healthy, idle system (`SKILL.md`'s missing-data rule — a zero or an empty section is "not collected" until shown otherwise).
   - Empty annotations + **one family empty while the others flow** (no query statistics, but system and PostgreSQL metrics present) → neither a gap nor idleness: a prerequisite on the server is missing, typically `pg_stat_statements` not loaded. `shared_preload_libraries` is not collected, but the extension's own parameters are (`pg_stat_statements.*`, in the `Customized%` category — `references/tools.md` → *Fields that are not what their name suggests*), and the library defines them when it loads: **no `pg_stat_statements.*` key in a returned parameter set means the library is not loaded** — say so from the data. Keys present do not prove the opposite (a `pg_stat_statements.*` line in `postgresql.conf` can appear as a placeholder without the library, and a loaded library still needs `CREATE EXTENSION` in the monitored database), so there, and when no parameter set was returned, ask rather than assert.

5. **Classify the events before writing anything.** Do this silently:
   - **Separate lifecycle from errors.**
   - **Collapse repeats.** Group identical (or same-pattern) error messages and detect the ~2-minute cadence. Each group becomes **one** incident with a start time, an end time (or "ongoing"), a repeat count, and a derived duration. **If the instance returned exactly 50 rows, the earliest visible row is the *latest* the incident can have started, not its real start** — the incident began at or before it, so the derived duration is a **floor**. Say "≥ N min, started at or before HH:MM (list truncated)" rather than a precise span, and offer to narrow the window to pin down the true beginning.
   - **Pair each incident with its recovery** — the first *monitoring started* / *reconnected* after the last error of the group. No pairing → still broken.
   - **Read what the error text points at.** The message is evidence of *where* the fault sits — in the network path, in the monitoring configuration, in the database's capacity, or in PostgreSQL's own state — and that is what the user needs to fix it. Classify each incident with the table below before writing the *Incidents & impact* section; when a message carries a SQLSTATE code, the code wins over the wording — **except where a row below names a message that narrows its code**: 53300 also covers a per-role and a per-database connection limit, and 57014 also covers a cancel request (an operator's, or the agent's own client-side deadline). There the wording decides the row, because the code alone would turn a monitoring-side limit into instance saturation, or a cancel into a server timeout.
   - **Correlate with the metrics.** Map each incident's span onto any gaps, zero-runs, or flatlines seen in the metric tools over the same window, so you can state which data is affected — after converting the annotation's UTC `time` to the window's local axis (*Timestamps are UTC* above).

   | What the message says | Where the fault is | What it means for the user |
   |---|---|---|
   | *connection refused*, *timed out*, *could not connect*, *no route to host* | Nothing listening at the address, or the host unreachable from the agent | PostgreSQL stopped, a restart in progress, a firewall or DNS change, or a wrong host/port in the monitoring configuration — the database itself may be fine for its own clients |
   | `FATAL: no pg_hba.conf entry`, *pg_hba.conf rejects connection* | The server's client-authentication rules: **no rule matched** the agent's connection (rules are read top to bottom, the first match wins, nothing falls back), or the first match was a `reject` rule | Not only an edit to `pg_hba.conf`: the agent's **source address** changed (agent moved to another host, NAT, IPv4 vs IPv6), or its SSL mode no longer fits the rule type (`hostssl` vs `hostnossl`), or the rule names another database or role. A monitoring-side fix, not a database fault |
   | *password authentication failed*, other *authentication failed* messages | The monitoring role's credentials: a rule **matched** and its method rejected them | The password was changed or expired (`VALID UNTIL`), or the method and the stored password disagree (a `scram-sha-256` rule against a password still stored as MD5). A monitoring-side fix, not a database fault |
   | *role … does not exist*, *database … does not exist* | The monitoring configuration vs the server's objects | The role or the database the agent connects to was dropped or renamed. A monitoring-side fix, not a database fault |
   | `53300` — *too many connections for role …* | The monitoring **role's** own `CONNECTION LIMIT`, not the instance | Same SQLSTATE as saturation, different fault: the instance may have plenty of slots left. A monitoring-side fix (raise or remove the role's limit, or check what else connects as that role) — never read as instance saturation |
   | `53300` — *too many connections for database …* | The `CONNECTION LIMIT` of the **database** the message names, shared by every non-superuser client of that database — not the instance | Not instance saturation, and **not** a monitoring-side fix: the limit counts every backend attached to that database, whatever its role, so applications connecting to it are refused too. Say which database is at its limit; the remedy (raise the database's limit, or find what holds its connections — the live session breakdown by database and application, with real-time access) is the database owner's |
   | `53300 too_many_connections` — *sorry, too many clients already*, *remaining connection slots are reserved …* | Connection capacity | The two messages are two bands: *remaining connection slots are reserved* = ordinary clients are at their ceiling (`max_connections` minus the reserved slots); *too many clients already* = every slot is taken. Either way a real database fault; the users are hitting it too — the band arithmetic is in `diag.md`'s connection-saturation row. The converse is not headroom: a superuser monitoring role, or on PostgreSQL 16+ a role granted `pg_use_reserved_connections` (with `reserved_connections` above 0), still connects inside the reserved band, so this error's *absence* says nothing about the applications. On 16+ that grant, with `reserved_connections` set above 0, is also the remedy that keeps the monitor connected while ordinary clients are at their ceiling; it does nothing while `reserved_connections` stays at 0, and nothing connects once every slot is taken (*too many clients already*), superuser included |
   | `57P03 cannot_connect_now` — *the database system is starting up / shutting down / in recovery* | PostgreSQL's own state | A restart, crash recovery or a standby not yet accepting connections — expect a *monitoring started* once it is up |
   | `42501 insufficient_privilege`, *permission denied* | The monitoring role's grants | The role lost `pg_monitor` (or a grant on an extension's view) — a monitoring-side fix |
   | `57014 query_canceled` — *canceling statement due to statement timeout*, *query timeout* | One collector's query ran longer than the statement timeout in force on the monitoring session | Partial degradation: the instance is slow or a catalog is huge, other collectors keep writing — pair with a load analysis, not an outage. The message does not say **which value** applied (instance, database, role or session level), and `statement_timeout` is not collected (`references/tools.md` → *Fields that are not what their name suggests*): ask for it before stating a number. A remedy is scoped to the monitoring role, never an instance-wide increase |
   | `57014` — *canceling statement due to user request* | A cancel request reached the collector's backend: `pg_cancel_backend`, or the client's own cancel — which is how a driver enforces a client-side query deadline | Not `statement_timeout`, but not proof of "no timeout" either: the agent's own query deadline ends in exactly this message. Alongside an agent *query timeout* annotation, or repeating on a loaded instance, read it as the row above — a slow instance or a huge catalog, paired with a load analysis. Only an isolated cancel with no agent-side timeout points at an operator or a tool; then ask who or what cancels monitoring queries |
   | *canceling statement due to conflict with recovery* (standby only) | Replay on the standby had to remove row versions the collector's snapshot still needed, or take a relation lock (or a buffer) the collector's query was holding | A replication-side event (`replication.md`), not a monitoring fault; repeated, it is the standby's replay-conflict settings at work |
   | *terminating connection due to idle-session timeout* (57P05, PostgreSQL 14+) | `idle_session_timeout` ended the agent's connection while it sat idle **outside a transaction**, waiting for its next statement | Only relevant if the agent keeps its connection open and idle between cycles — a connection opened per cycle never idles long enough to trip it. The value is not collected: ask for the one set on the monitoring role. A monitoring-side fix: exempt the monitoring role at role level |
   | *terminating connection due to idle-in-transaction timeout* (25P03) | `idle_in_transaction_session_timeout` ended the agent's connection while it sat idle **inside an open transaction** | Only relevant if a collector leaves a transaction open between statements. The value is not collected: ask for it. A monitoring-side fix: exempt the monitoring role at role level, or have the collector close its transactions |
   | *terminating connection due to transaction timeout* (25P04, PostgreSQL 17+) | `transaction_timeout` ended the agent's connection because one collector's **transaction** — running a statement or idle in it — outlived the value, counted from its start | **Not** conditional on a kept-open connection: a connection opened per cycle still hits it when one collector's transaction (a single slow statement in autocommit, or several catalog queries in one transaction) runs longer than the value, and the whole connection drops, so the rest of that cycle is lost too. Read it like the statement-timeout row above — the instance is slow or a catalog is huge — before exempting the role. The value is not collected: ask for it |
   | *could not open file*, *disk full*, `53100 disk_full` | The server's storage | A database fault the users feel too — hand off to `diag.md`'s disk-full differential |

   The first row is the one most often misread: *connection refused* on the monitor does not say the database is down for its applications — they may connect through another address or pooler. Say "the monitor could not reach it", and let `diag.md` or the user confirm the application side.

   | Signature in the stream | What it means |
   |---|---|
   | One *monitoring started*, no errors | Monitoring healthy — clean run |
   | Error(s) then a *monitoring started* / *reconnected* shortly after | Transient incident, self-recovered; metrics missing only in the gap |
   | Same error repeating every ~2 min | Agent stuck in a **restart loop** — one persistent, unresolved problem; monitoring down for the whole span |
   | Error series running to the end of the window, no recovery event | Monitoring **still broken** now — most recent data is missing |
   | Bursts of *query timeout* but metrics still flowing | Partial degradation — some collectors failing, not a full outage |
   | A single zero point on counter-based metrics, collection otherwise continuous, no error annotation | A **statistics reset**, not a monitoring incident: the agent clamps a reset inside a cycle to 0. Which counters zeroed says which reset it was. **Every family at once** (database counters, checkpoint counters, I/O, query statistics) → a crash restart or an immediate shutdown: check `start_time` from `get_instances`. **One family alone** → a manual reset of that family, which `start_time` cannot show: `pg_stat_reset()` zeroes one database's own counters only, `pg_stat_reset_shared()` the checkpoint, WAL and I/O counters, `pg_stat_statements_reset()` the query statistics. The reading rule is `diag.md`'s *Counter-reset rule* |

6. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**, prose on the next line. Omit any section with nothing to report.

   ```markdown
   ## Monitoring annotations — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Monitoring health
   One-line verdict for the window: healthy · transient incident (recovered) · sustained outage (recovered) · still broken now. The single most important read.

   ### Event timeline
   The chronological event table — this is the visualization for this analysis (see *Visualization* below). Collapsed: one row per incident or notable lifecycle event, not one row per retry.

   ### Incidents & impact
   For each incident: what broke, when it started, how long (and whether it was a 2-minute restart loop), whether it recovered, and which metric windows are affected as a result. Cross-reference any metric analysis already run this session.

   ### Lifecycle events
   Only if noteworthy — a configuration change, a newly discovered instance, an agent that moved. Skip routine start/stop lines.
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: the **event timeline keeps its own shape** — a chronological sequence is one of the core file's prose/bullet carve-outs, and it is evidence rather than a finding. Translate agent jargon in every line: *"connection refused"* → *"the monitor couldn't reach your database"*, *"query timeout"* → *"a monitoring query took too long and was cancelled"*, *"no pg_hba.conf entry"* → *"the database's access rules don't let the monitor in from where it connects"*, *"password authentication failed"* → *"the monitor's password was refused"*, *"too many connections for role"* → *"the monitoring account hit its own connection limit — a limit on the monitor's account, not a sign that the database is full"*, *"too many connections for database"* → *"that database has reached the connection cap set on it, so your application's new connections to it are refused too"*. TECHNICAL gets the raw agent messages.

7. **Offer next steps** — 2–4 concrete options tied to what the stream showed:
   - If an incident overlaps a metric gap → re-run the affected metric analysis on a window that **excludes** the outage, so the user sees clean data.
   - If an incident is classified as a **database fault** in the step-5 table — instance saturation (`53300` *too many clients already* / *remaining connection slots are reserved*) or disk full (`53100`) — → offer the **diagnostic analysis** (`references/analyses/diag.md`) on the same instance over **this** window: it is the hand-off the *Analysis router* promises (*who gets the error decides the route*). Keep the window — the incident is what that analysis examines, so the "excludes the outage" re-run above does not apply to it. The per-role `53300` row and every monitoring-side row are **not** this case; they get a monitoring-side fix, never a diagnostic hand-off. A recovery conflict hands off to `references/analyses/replication.md` instead.
   - If monitoring is **still broken** → suggest checking `get_platform_status` (the platform side), and (real-time access only) `get_current_sessions`, which exercises the **agent route** — the dispatcher reaching the agent and the agent reaching PostgreSQL — so a *no live route* error there confirms the monitoring path is down, while a successful snapshot proves the agent can query PostgreSQL right now. Neither says whether the applications can reach the database; don't present either as a PostgreSQL reachability test.
   - If it was a clean window → offer the underlying workload/real-time analysis the user probably wanted.
   - Widen or shift the window to find the start of an ongoing incident.
   - Generate the assistant-built report — a standing option (`SKILL.md` → *The closing-block invariant*).
   - Generate a PDF report for this period (generated by the Datasentinel platform) — **only when this review is scoped to a single instance.** A fleet-wide monitoring-health review (*"is monitoring healthy across production?"*) hides this option, because a server-side PDF is a report on one instance; see `references/response-close.md` → *Which report options a menu carries* (the rule `SKILL.md` → *The closing-block invariant* delegates to it). On a fleet-wide review the per-instance follow-up above is what leads to it.

## Visualization

Annotations are **discrete events, not a continuous metric family**, so this analysis does **not** emit Chart.js charts — a documented deviation from the default "every analytics result gets a chart" rule in `SKILL.md` (same spirit as the empty-metrics carve-out). What changes vs. other analyses:

- **Key points still applies, unchanged** — metric cards via `show_widget` when charts are on, a two-column Markdown table when off. It opens the response in every environment, exactly as elsewhere.
- **The body visualization is the *Event timeline* table**, in *both* chart-on and chart-off environments. Render it as a collapsed chronological Markdown table — **one row per incident or notable lifecycle event, never one row per 2-minute retry**. Columns: `Time` · `Instance` (only when fleet-wide) · `Event` · `Count` (retries, if a loop) · `Read` (a one-phrase interpretation — *"restart loop"*, *"recovered after 6 min"*, *"still failing"*).
- The same caps and jargon rules as any other table apply: ≤ 10 rows (collapse aggressively — that's the whole point), profile-appropriate language in every cell.

## Full response stack — worked example (TECHNICAL, charts on)

```
1. ## Monitoring annotations — pg-crm-3330@:9342, 02:00–04:00 local

2. show_widget call — Key points metric cards (single call, 3 cards):
     "Monitoring status — Down 38 min — connection refused, restart loop"
     "Incidents — 1 — recovered at 02:51"
     "Data affected — 02:13–02:51 — workload & system metrics missing"
   ↑ Block 2. First widget call. MUST come before anything else. Metric cards, not a chart.

   (No Chart.js charts for this analysis — the Event timeline table below is the visualization.)

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### Monitoring health
   One line: sustained outage, recovered. Monitoring was down 02:13–02:51.

5. ### Event timeline
   | Time          | Event                          | Count | Read                 |
   |---------------|--------------------------------|-------|----------------------|
   | 02:13         | connection refused             | 19    | restart loop (~2m)   |
   | 02:51         | monitoring started             | —     | recovered            |
   ↑ Collapsed — 19 retries shown as one row with a count, not 19 rows.

6. ### Incidents & impact
   1–2 sentences: the agent could not reach the instance from 02:13 (connection
   refused — nothing listening at the address, or the host unreachable from the
   agent), retried every 2 min for 38 min, and reconnected at 02:51. All workload
   and system metrics in that interval are absent — gaps in those analyses are
   this monitoring outage, not an idle DB. Whether the applications could connect
   during it is not in this data. (Times shown converted from the annotations'
   UTC stamps to the window's local axis.)

7. ### Lifecycle events (only if noteworthy)

8. **What would you like to do next?**
   2–4 numbered options.
```

For PLAIN profile, replace step 3 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. The Key points cards (block 2) and the Event timeline table are unchanged in shape.

## Full response stack — charts off

```
1. ## Monitoring annotations — pg-crm-3330@:9342, 02:00–04:00 local

2. ### Key points
   | Metric             | Value                                               |
   |--------------------|-----------------------------------------------------|
   | Monitoring status  | Down 38 min — connection refused, restart loop      |
   | Incidents          | 1 — recovered at 02:51                               |
   | Data affected      | 02:13–02:51 — workload & system metrics missing     |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### Monitoring health
   One-line verdict.

5. ### Event timeline
   The collapsed chronological table (same shape as the charts-on version — it is
   the visualization in both modes, so it is NOT a "chart fallback" table).

6. ### Incidents & impact
   Interpretation + which metric windows are affected.

7. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*). The *Event timeline* table is the body visualization (it takes the chart slot) and never sits above it.
