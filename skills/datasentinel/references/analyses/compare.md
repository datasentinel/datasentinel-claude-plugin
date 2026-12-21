# Comparison analysis (two windows)

Side-by-side comparison of **two time windows on the same instance** — a baseline and a comparison window — to answer *"did it get worse, and what changed?"*. *"Is today worse than yesterday?"*, *"did the 14:00 deploy slow us down?"*, *"compare this morning with last Monday morning"*, *"has anything regressed since the migration?"*.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user names **two periods** (*"today vs yesterday"*, *"before and after the deploy"*, *"this Monday vs last Monday"*) or a **change event** with an implicit before/after (*"since the migration"*, *"after the release"*).
- A `workload.md` analysis found a problem and the user asks *"was it like this before?"* — the analysed window becomes the comparison window; the baseline still needs confirming.

One window only → `workload.md`. One *query* suspected of regressing → `query.md` (its plan history over a single window often answers it directly; come back here if the regression turns out to be workload-wide). Two *instances* compared → that's a `fleet.md` question, not this file.

## Windows — the one rule that's different here

Everything in `references/time-windows.md` applies to **each window independently**, plus:

- **Two explicit windows, both confirmed before any call.** Baseline first, comparison second. A change event (*"the deploy at 14:00"*) gives the boundary, not the windows — propose symmetric windows around it (e.g. 12:00–14:00 vs 14:00–16:00) and confirm.
- **Same duration, strongly preferred.** Equal windows make every number directly comparable. If the user insists on unequal windows, compare **rates** rather than raw totals, and say so once. Only the `get_top_queries` window sums need normalising (`total_time`, `calls`, block counts, `wal_bytes` — divide by the window length); average active sessions is **already a rate** and the per-call fields (`time_per_call`, `rows` per call, blocks per call) need no normalisation — dividing either by the hours would invent a regression.
- **Like for like.** Flag (don't block on) obvious apples-to-oranges pairs — a busy Monday morning vs a quiet Sunday night answers "is Monday busier than Sunday", not "did we regress". Propose the same weekday/time-of-day when the user's goal is regression detection.
- Each window ≤ 24h, local time unless the user states UTC — unchanged.

## The batch

Per window, the core pair: **`get_workload`** (load level + wait mix) and **`get_top_queries`** (the query set and its stats). Two windows × two tools = **one parallel batch of 4 calls** (within the cap of 5). The reading gate applies to each response individually.

Escalation batch — only when the core comparison surfaces a shift that needs corroborating, same pairing per window (cap 5 per batch):

- Wait-mix shift toward I/O, or cache-behaviour suspicion → `get_postgresql_metrics` ×2 (also brings **parameter changes** — see below).
- Host suspicion (same queries, slower everywhere) → `get_system_metrics` ×2.
- Object-level churn (a table suddenly hot) → `get_top_tables` ×2 (mind its hourly `xx:59:59` sampling — see `references/tools.md`).

**`get_postgresql_metrics` lists PostgreSQL parameters that changed during the period** — for a before/after question this is prime evidence. When the comparison window contains a config change, surface it in the verdict; a plan-affecting GUC change can explain a regression no query diff will.

## How to compare (read before interpreting)

- **Decompose the delta: four branches, not two.** More total load can be more **traffic** (calls up, per-call time flat — capacity story), worse **efficiency** (calls flat, per-call time up, blocks per call up, plan different — regression story), **data growth** (calls flat, per-call time and blocks per call up, plan *identical* — the same plan over a bigger table; `query.md` reads the same branch from the plan history), or **contention** (calls and per-call work flat, the `Lock:*` / `LWLock:LockManager` share of the wait mix up — the statements wait for each other, not for their own work → `locks.md`; a rise in the WAL-path LWLocks is a WAL shape, in `BufferMapping` / `BufferIO` an I/O shape, and in `BufferContent` (the `Buffer` content-lock events on PostgreSQL 19) hot-page contention (`query.md` / `tables.md`), per `references/tools.md` → *Wait-event names — spelling by version*). Split every headline delta this way before naming a cause; the arithmetic must close — with calls +6 % and average active sessions ×2.4, per-call time is up about ×2.25 (+125 %), not ×3 — a per-call figure that outruns the load delta belongs to one query, not to the instance. **A plan flip in the efficiency branch does not name its cause.** A **statistics refresh** between the windows is a cause apart from a data change, and this file never settles which it was: `query.md` does, from both windows' plans and the tables' analyze timestamps (its step 3, *Regression framing gets two windows*), through the hand-off below.
- **Compare the wait *mix*, not just the level.** Same total load but a shift from the `CPU` bucket to I/O = the working set fell out of cache, a plan flipped to seq scans, **or the instance restarted** between the windows with a cold cache — check `start_time` from `get_instances` against the boundary before naming either of the first two (a change event's symmetric windows put the deploy transient *inside* the comparison window). Read `DataFileRead` as a shared-buffer **miss**, not a disk read: it fires on kernel-page-cache hits too, so an I/O-dominant mix says "working outside `shared_buffers`", and only `blk_read_time` or the host's disk latency says the reads reached storage. `CPU` here is the platform's bucket for sessions *running on CPU*, not a measurement of host CPU use (`references/tools.md` → *Wait-event names — spelling by version*). The shape change is often the finding.
- **Diff the query sets three ways:** *regressed* (same statement, worse per-call time or more load), *new* (appeared in the comparison window — releases ship new queries), *disappeared/improved*. Match statements on **`query_md5_id`**, never on the visible text, which can be empty or truncated — the id is the MD5 of the normalised text, so a text change across a major upgrade produces a *new* id, which is cause (4) below; never surface the id (suppression rules apply). Before calling a statement *new* or *disappeared*, rule out the four ways a statement that ran in both windows is visible in only one, in this order: (1) **the platform's own filter** — the agent records a statement in a cycle only when it reached **2 calls or 1 s of total time** in that cycle, and stops recording *new* statements for the day once the instance's **daily statement limit** is hit (`references/tools.md`, the `get_top_queries` row), so a light statement flickers in and out and a late-day release's queries may be missing entirely; (2) **`pg_stat_statements` eviction** — at `pg_stat_statements.max` entries (5000 by default) the least-executed are discarded, visible as a rising `dealloc` count; (3) a **stats reset** (`pg_stat_statements_reset()`, or a crash — see `diag.md`); (4) a **major-version normalisation change** (PostgreSQL 18 squashes `IN (…)` lists to one placeholder, so the same query gets a new fingerprint). Only after those is "new" a release's query. **No percentage on a zero baseline**: a statement absent from one window gets its absolute weight in the other, never "+∞ %".
- **Relative deltas lie at low baselines.** "+300%" on a query that went from 10 s to 40 s of total time in the window is noise; always pair the percentage with the absolute weight in the window.
- **A regressed query's *why* lives in `query.md`.** This file establishes *what* changed; the plan-level answer (index gone, plan flip, stats stale) is the single-query deep-dive's job — hand off, don't inline it.
- **The per-tool `analysis_guide` wins** over the heuristics above when they conflict — `SKILL.md` → *Interpreting analytics responses*.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md`. Both windows target the **same** instance.

2. **Resolve both windows** per *Windows* above. **No tool call until both are confirmed.** The pre-call display names both: *"Comparing `pg-crm-3330@:9342`, baseline Mon 14:00–16:00 vs comparison Tue 14:00–16:00 local."*

3. **Fire the core batch** — `get_workload` + `get_top_queries` for each window, one parallel batch of 4. Read each response's `context` before its `metrics`.

4. **Escalate only if needed** (see *The batch*). One escalation batch at most before synthesising; further corroboration becomes a next-step option.

5. **If one window is empty**, call `get_annotations` over that window **before** calling it quiet — an empty window is as often *not collected* (agent stopped, collection errors, the instance down) as *no activity*, and the two are different findings: "nothing to compare against — the instance was idle" versus "nothing to compare against — monitoring was not collecting". Say which, plainly. Offer to shift the empty window (a different day, a wider span) rather than fabricating a comparison.

6. **Synthesise** using the template below. Every number that appears comparatively shows **both values and the delta**. Each section title is a **Markdown `###` heading on its own line**. Omit sections with nothing meaningful.

   ```markdown
   ## Comparison — <instance>, <baseline window> vs <comparison window>

   ### Key points
   2–6 headlines — each a delta with direction and magnitude ("Load — ~4 → ~10 avg active
   sessions — 2.4×"). See *Key points* in `references/visualization.md` for the mandatory rendering. Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Verdict
   Better / worse / unchanged, the dominant driver (traffic vs efficiency vs config vs host),
   in one or two sentences.

   ### Load & wait shift
   Side-by-side: total session load and the wait-class mix per window; what grew, what shrank.

   ### Query changes
   Three groups — regressed, new, improved/disappeared — with per-query before/after load and
   per-call time. Rank by absolute impact on the delta.

   ### Configuration & host  *(only when escalated or a parameter change was detected)*
   Parameters that changed between/within the windows; host-level deltas.
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: deltas in plain language in every line — *"the database was doing 2.4× more simultaneous work than yesterday"*, *"this query takes 3× longer per run than before the deploy"*. TECHNICAL keeps the technical framing.

7. **Offer next steps** — 2–4 options tied to the delta:
   - Drill into the top regressed query (`query.md`) — did its plan change? The hand-off carries the statement's `query_md5_id` **and both confirmed windows**, so `query.md` can read the plan history across the boundary instead of over one window and come back with *plan flip* vs *same plan, more data*; the id and windows travel in the call, never in the visible text.
   - If the wait mix shifted to I/O / locks / host → the matching deep-dive (`io.md` / `locks.md` / `system.md`) on the comparison window. `system.md` is TECHNICAL-only (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*) — for a PLAIN-profile user, offer `io.md` or `workload.md` on that window instead.
   - If the **configuration delta is the dominant finding** → hand off to `references/analyses/config.md` rather than expanding the comparison in place; it owns the whole-parameter-set review, the restart correlation, and whether a changed value is actually in effect. TECHNICAL-only (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*) — for a PLAIN-profile user, don't offer it; the configuration finding still reaches them from here, as a verdict. Note the division of labour: `config.md` reads the parameters and hands the *behavioural* correlation back to this file, which is the one that can establish before-and-after.
   - Shift or widen either window (e.g. same window one week earlier as a second baseline).
   Both standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*). A platform PDF covers **one** window — offer one per window; the assistant-built report is the one that can hold the full side-by-side.

## Charts

Charts sit in block 3 of the Response stack (after the Key points widget, before the textual summary — see `SKILL.md`). **Don't emit a chart `show_widget` call before the Key points widget.** The comparison is inherently paired — favour grouped/side-by-side forms:

- Wait-class mix per window — grouped or paired stacked bars, categorical wait-class palette (same class, same colour in both windows).
- Top delta-driving queries — paired bars (baseline vs comparison load per query).
- When escalated: paired host or cache metrics.

Don't overlay the two windows on one time axis unless durations match; two aligned panels are clearer. Cap at 4 charts.

## Full response stack — worked example (TECHNICAL, charts on)

```
1. ## Comparison — pg-crm-3330@:9342, Mon 14:00–16:00 vs Tue 14:00–16:00 local

2. show_widget call — Key points metric cards (single call, 4 cards):
     "Load — ~4 → ~10 avg active sessions — 2.4×"
     "Driver — efficiency, not traffic — calls +6%, per-call time +125%"
     "Wait shift — CPU-dominant → I/O-dominant (DataFileRead 55%, PostgreSQL 16)"
     "Top regression — SELECT … FROM orders — < 1 → ~4 AAS"
   ↑ Block 2. First widget call. MUST precede any chart.

3. show_widget — Grouped stacked bar: wait-class mix, baseline vs comparison
4. show_widget — Paired bar: top 6 delta-driving queries, before vs after
   ↑ Block 3. Up to 4 charts.

5. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

6. ### Verdict
   Tuesday is a genuine regression: traffic is flat (+6% calls) but per-call time more than
   doubled (+125%), and the load shape flipped from the CPU bucket to shared-buffer misses — the
   instance did not restart between the windows (start_time predates Monday), so this is
   consistent with a plan flip on the top query, whose own per-call time is up ~14× (fewer than one → ~4 AAS
   on flat calls) and accounts for most of the instance delta.

7. ### Load & wait shift
   Side-by-side table (Metric, Baseline, Comparison, Delta).

8. ### Query changes
   Regressed (1), new (2 — shipped in the release), improved (0); ranked by delta impact.

9. **What would you like to do next?**
   Lead with "drill into the regressed query's plan".
```

For PLAIN profile, replace step 5 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. Blocks 1–3 and the closing menu are unchanged in shape.

## Full response stack — charts off

```
1. ## Comparison — pg-crm-3330@:9342, Mon 14:00–16:00 vs Tue 14:00–16:00 local

2. ### Key points
   | Metric         | Value                                              |
   |----------------|----------------------------------------------------|
   | Load           | ~4 → ~10 avg active sessions — 2.4×                |
   | Driver         | efficiency, not traffic — per-call time +125%      |
   | Wait shift     | CPU-dominant → disk-read-dominant                  |
   | Top regression | SELECT … FROM orders — < 1 → ~4 avg sessions       |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### Verdict
   One or two sentences.

5. Scaffold sections (### Load & wait shift, ### Query changes, ### Configuration & host).
   The side-by-side tables carry the comparison; where a chart would have sat, embed an
   inline `### Key observations` fallback table (see *Chart fallback* in `references/visualization.md`).

6. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*).
