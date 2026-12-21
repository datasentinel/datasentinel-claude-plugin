# Data visualization — rendering the blocks

This file holds the **rendering detail** for every visual block this skill mandates: what a *Key
points* block contains, how a chart-off fallback table is built, the pre-chart and pre-send
checklists, what each analysis type should convey, and the two colour palettes.

**Read it end-to-end before drafting the first analytical response of the session** — the gate is in
`SKILL.md` under *Data visualization*. It stays loaded for the rest of the session; it does not need
re-reading per response.

**What is *not* here — and why.** The four rules that decide *whether* and *through what mechanism* a
visual renders stay in `SKILL.md`, because they are resolved before this file is ever loaded and are
consumed by all 17 analysis files:

- *Default behaviour* — a visual accompanies every analytics result; the one opt-out.
- *Chat rendering compatibility* — the unconditional ban on raw HTML in a chat response.
- *Render-mode ladder* — rung 1 (a tool draws inline) vs rung 2 (Markdown), and how the rung is
  resolved and degraded. This is also where **"charts on" / "charts off"** are defined.
- *Response stack — fixed order* — the block order every analytical response follows.

`SKILL.md` remains **authoritative** over this file. Where the two appear to disagree — on block
order, on the rung, or on the raw-HTML ban — `SKILL.md` wins, and the disagreement is a bug in this
file. The terms *rung 1*, *rung 2*, *charts on*, and *charts off* are used below exactly as `SKILL.md`
defines them.

---

## Key points (always — opens every analysis)

**Procedural gate — read this before every analytical response, in every environment.** The first visible block under the `##` top-line header must be the Key points block. Two renderings, same rule:

- **Charts on (rung 1 — a visualization tool is available, not opted out):** the first visual you emit in the response must be the Key points metric-card block. If you find yourself about to emit a chart without having emitted Key points first — stop, and emit Key points first.
- **Charts off (rung 2 — opt-out, or no inline chart tool):** the first `###` block after the `##` header must be `### Key points` as a two-column Markdown table. If you find yourself about to write `### Headline`, `### Finding 1`, `### Top wait events`, or any other `###` section as the first block — stop, and emit the `### Key points` table first.

This holds for every analytical flow: workload, query drill-down, system metrics, top tables, real-time. It holds whether the response has one chart or four, or none. It holds regardless of how short or how long the textual summary is going to be. It holds at every rung of the ladder — a host without `show_widget` gets the Key points as a Markdown table, never as raw HTML and never deleted. If you draft a response that violates this gate, the draft is wrong — move Key points to the top before sending.

The widget carries 2–6 headline findings that let the user grasp the situation before reading any prose, chart, or table. This block is mandatory for both historical (workload, query drill-down, system metrics, top tables, …) and real-time analyses, and it renders in **both** chart and no-chart environments. Only the rendering differs.

**Shape of a key point.** Three parts: a **label** (what the metric is), a **value** (the number or short fact), and a **qualifier** (one phrase of interpretation). Aim for "Peak CPU — 91% — spike at 14:18", not "CPU was high". The qualifier is where the signal lives; a raw number without context is noise. Skip the qualifier only when the value is entirely self-explanatory (rare).

**What to pick.** The 2–6 points are the *headlines* of the analysis — the things you'd text a colleague if you only had one message. Cover the dominant pressure (top wait, CPU spike, blocking chain), the most load-bearing query, any threshold-crossing metric, and any standout outlier. Don't pad to six if four are enough; don't trim to two if five matter. Same jargon rules as charts and prose — the profile-based replacement tables in the active profile file (`communication-style-technical.md` or `communication-style-plain.md`) apply to every label, value, and qualifier.

### Rendering when charts are available (rung 1 — a visualization tool is available, charts not opted out)

Render the key points as **metric cards** — a compact row of cards (typically 2–3 per row, wrapping on narrow viewports) at the very top of the analysis, before any chart. Each card shows the label on top, the value prominent in the middle, and the qualifier as a small caption below. Use the same colour semantics as charts: neutral for baseline, amber for elevated, red for alarming. **One `show_widget` call for all the cards, not one per card.**

Order of the response in this mode: **metric-card key points → charts → textual summary**. Don't also restate the key points in prose — they're already the loudest element on screen.

**Key points at rung 1b.** A rung-1b tool draws charts; it rarely draws cards. If it has a native card or KPI block, use it exactly as above. If it does not — the code-execution case, where the only output is a plotted figure — the Key points block is the **two-column Markdown table** of *Rendering when charts are not available* below, in the same position (the first block under the `##` header), and the charts that follow it are drawn by the tool. Do not draw the cards as a figure: a picture of six numbers reads slower than the table and cannot be copied. The banner's Charts row still says **On**, because the charts are drawn; only the cards fall back, and that is not the silent downgrade *Degradation is never silent* forbids, since nothing is dropped and the charts are there.

### Rendering when charts are not available (rung 2 — opt-out, or no inline chart tool)

Render the key points as a **two-column Markdown table** immediately under the top-line `##` header, **above** the `### Key observations` fallback table and above every analytical `###` section. The first column is the label; the second column concatenates the value and the qualifier separated by an em-dash.

   ```markdown
   ## Workload analysis — prod-db-01, 14:00–15:00 local

   ### Key points

   | Metric                  | Value                                              |
   |-------------------------|----------------------------------------------------|
   | Peak load               | ~3× the window's usual level (dominant event)      |
   | Dominant wait           | Actively running on CPU — 43% of total activity    |
   | Top query               | `UPDATE orders SET status = …` — 34% of DB time    |
   | Blocking                | 1 chain, 4 waiters held for 22s — likely root cause|

   ### Top wait events (last hour)
   …
   ```

No heading above *Key points* other than the report's top-line `##`. Don't add an intro sentence ("Here are the highlights…") — the table is the lead.

**Pre-send checklist for charts-off responses (run before every analytical response drafted without charts):**

0. Is this response *entitled* to be charts-off — a user opt-out, or **no inline chart tool at all**? Three things make a draft charts-off by mistake: `show_widget` is available and the user hasn't opted out; `show_widget` is absent but **no search for a rung-1b tool was ever run**; or the session was written off as a terminal because it has file or shell tools. In all three the draft is on the wrong rung: go back to the *Render-mode ladder*, resolve it properly, and render the visual at rung 1 instead. Neither "it wasn't in my tool list" nor "this looked like a CLI" settles it.
0b. Is the draft free of raw HTML — no `<table>`, `<div>`, `<section>`, `<span>`, `<svg>`, or inline `style=`? Rung 2 is Markdown. See *Chat rendering compatibility*.
1. Is `### Key points` the **first** `###` block under the `##` top-line header? (Not `### Headline`, not `### Finding 1`, not `### Overall session load`, not `### Active sessions`.) If no — stop, move it.
2. Is the Key points block rendered as a **two-column Markdown table** (not bullets, not a prose paragraph, not an inline list)?
3. Are there between **2 and 6 rows** — one per headline finding?
4. Does every row follow the `label | value — qualifier` shape, not just `label | value`?
5. Are labels, values, and qualifiers translated for the active profile? (PLAIN: no `LWLock:*`, no `blk_read_time`, no `pg_stat_*`. TECHNICAL: raw codes paraphrased, object names kept.)
6. No `### Key observations` fallback table substituted for `### Key points` at the top? (They coexist; the first opens the response, the second goes inside scaffold sections where charts would have been.)
7. Every session-load figure expressed as a **share, an average/peak active-session count, or a ratio** — no raw `samples` / `samples_total` values and no *Samples* column? (See *Raw sample-count suppression* in `references/communication-style-core.md`.)
8. If the response analyses a **specific query or an execution plan**: is that SQL — and that plan text — actually in the draft as a fenced code block (or an announced excerpt when it exceeds the length gate)? Being on rung 2 is not a reason to drop it; code fences are Markdown. See *Showing the query and the plan* in `references/communication-style-core.md`.
9. Every table inside the width pass — ≤ 5 columns, one long-identifier column, no second prose column beside the metrics (the all-prose findings tables don't count) — with no identifier truncated to get there? Charts off means *more* tables, so this is the rung where a sideways-scrolling table is most likely. See *Every table goes through a width pass* in `references/communication-style-core.md`.

If any box is unchecked, the draft is wrong — fix before sending. This checklist is the charts-off mirror of the *Pre-chart checklist* under *When and how*, below in this file.

## Chart fallback (user opted out, or no inline chart tool)

When charts are suppressed, lead the relevant section with a compact Markdown table that surfaces the three-to-six most important points the chart would have conveyed — then write the interpretation underneath. The table must *enrich* the analysis, not restate the raw tool output. Each row should carry a concrete signal: a metric, a magnitude, and (where it helps) a quick read of whether it's normal, elevated, or alarming.

Guiding principles:

- **Pick the right axis.** Whatever the chart would have ranked or plotted along its main axis is what drives the rows of the table (top wait events, top queries, metrics over time, etc.).
- **Always include a magnitude column.** A percentage, a count, a duration, or a rate — whichever makes the relative weight of each row obvious at a glance.
- **Add a short "Read" or "Note" column when it helps.** One phrase per row, not a sentence. Use it to flag what's normal vs. what stands out (*"dominant"*, *"elevated"*, *"expected at this volume"*, *"likely root cause"*). Skip the column entirely if every row is roughly equivalent.
- **Same jargon rules as charts.** The profile-based jargon replacement tables in the active profile file apply to every cell: a PLAIN table never shows `LWLock:WALWrite` or `blk_read_time`, a TECHNICAL table never shows `query_md5_id` or `pg_stat_statements` as a data source.
- **Same caps as charts.** ≤ 10 rows for ranked tables; ≤ 6 rows when the table is standing in for a summary donut or KPI card. Sample long time-series into a handful of representative points (start / peak / end) rather than dumping sixty rows.
- **Width is capped too, not just rows.** ≤ 5 columns, at most one of them holding long unbreakable identifiers and no second prose column beside the metrics (the all-prose findings tables are not what that means) — a table of long instance or relation names does not wrap and scrolls sideways on a narrow window. The rule lives in `references/communication-style-core.md` → *Every table goes through a width pass*; don't restate it here, apply it.
- **Empty-metrics carve-out still applies.** If the underlying data is literally empty, say so in one sentence and move on — don't build an empty table.
- **Don't title it "Chart replacement" or apologise.** The user knows charts are off. Give the section a neutral heading like `### Key observations` or `### Top wait events` and get on with it.

For concrete no-chart fallback examples (Workload / PLAIN, Top queries / PLAIN, System metrics / TECHNICAL), see `references/chart-examples.md` — load it when you're about to render a fallback table and want a template to copy from.

## When and how

Charts sit between the Key points block and the textual summary — block 3 of the *Response stack* (`SKILL.md`). Do not emit a chart without having emitted the Key points block first; that's the single most common failure of this skill. Don't restate the chart in prose once it's rendered.

**Pre-chart checklist (run before every chart, at any rung):**

0. Rung resolved for this session, and is this chart being rendered at it? Rung 1 is a tool-drawn chart — `show_widget` (1a) or another tool that draws inline (1b); rung 2 is a Markdown *Key observations* table. **If the session resolved to rung 2 outside an opt-out, was that after actually searching for a 1b tool, or after assuming there wasn't one — or after writing the host off as a terminal because it has file tools?** Either assumption is the failure — resolve it properly before drawing this chart as a table. No raw HTML at either rung — see *Chat rendering compatibility* in `SKILL.md`.
1. Key points block already emitted in this response? If no — stop, emit it first.
2. ≤ 10 rows / bars on the chart? (Sample long time-series into ≤ 60 points.)
3. Labels translated for the active profile? (PLAIN: no `LWLock:*`, no `blk_read_time`. TECHNICAL: raw codes paraphrased, object names kept.) **And, for PLAIN only — is this chart built from `get_system_metrics`, `get_postgresql_metrics`, `get_postgresql_stat_io`, or `get_replication_metrics`? If yes, don't render it at all, at either rung** — translating its labels doesn't make it legal, because the data *is* the precise analysis. See *Infrastructure metrics — PLAIN-profile restriction*.
4. Right palette for this chart? Wait-class breakdown → categorical (CPU green · I/O blue · locks red · IPC violet · client slate · other amber). Single-metric magnitude → severity (green/blue normal · amber elevated · red alarming). One palette per chart, never blended.
5. Ordering rule respected? (Key points → charts → textual summary.)
6. This response's chart count still ≤ 4 after this call?
7. Session-load values plotted as **shares, averages/peaks, or ratios** — never raw `samples` / `samples_total` counts, and no *Samples* axis title? (See *Raw sample-count suppression* in `references/communication-style-core.md`.)

If any box is unchecked, fix before rendering the chart.

**Pick the most relevant chart type for the data — don't default to one.** Bar, horizontal bar, pie/donut, stacked bar, line, area, treemap: choose whatever conveys the signal best for the shape of the data at hand (categorical breakdowns, magnitude rankings, parts-of-a-whole, time series, …). The table below says **what each analysis should convey**, not which chart type to draw — the chart type is your call. The **one exception is blocking**, where a blocker → victim **dependency diagram** is the right structural shape and is named explicitly.

| Analysis type | What to convey |
|---|---|
| Workload / `get_workload` | Top wait events by total session load; active sessions over time where the data has it |
| Top queries / `get_top_queries` | Top N queries by the chosen `by` metric; truncated SQL as labels |
| WAL / `get_top_queries` by `wal_bytes` | Top statements by WAL generated (log scale when one dominates); WAL bytes per row changed as the amplification discriminator |
| Blocking / `get_blocking_scenarios` | Only if blocking is present: a **dependency diagram** (blocker → victim), or otherwise convey lock wait times |
| System metrics / `get_system_metrics` | CPU %, memory %, and I/O read/write over time — **TECHNICAL only** |
| PostgreSQL metrics / `get_postgresql_metrics` | Buffer hit rate over time; checkpoint frequency — **TECHNICAL only** |
| PostgreSQL I/O / `get_postgresql_stat_io` | Reads vs hits by backend type/context; writebacks/extends by context — **TECHNICAL only** |
| Top tables / `get_top_tables` | Top tables by the chosen `by` metric |
| Query details / `get_query_details` | Wait-event breakdown; execution time over the window if plan data has timing |
| Replication / `get_replication_metrics` | Per-standby write vs replay lag; lag distribution (typical vs the slowest 5% of the window); unreplayed WAL backlog — **TECHNICAL only** |
| Annotations / `get_annotations` | No chart — render as a chronological event list/table; use to annotate or explain gaps in other charts |
| Live plan / `get_current_execution_plan` | No chart — the plan text in a plain code fence is the body, after the captured plan's fence when there is one; an optional node table (≤5 columns) sits alongside, never instead |
| Real-time snapshot | Active sessions by wait event; CPU over the last 3 min — the CPU chart is **TECHNICAL only** |

**The four `TECHNICAL only` rows above are the infrastructure-metric restriction** (see *Infrastructure metrics — PLAIN-profile restriction* in `SKILL.md`). For a PLAIN-profile user, don't render these charts and don't substitute a *Key observations* table carrying the same numbers at rung 2 — a chart of host CPU over time is a precise analysis whichever rung draws it. The finding itself still ships, as a verdict in the prose and a Key points card. Charts built from `get_workload`, `get_top_queries`, `get_top_tables`, `get_query_details`, and `get_blocking_scenarios` are unaffected for both profiles — which is most of what a PLAIN-profile user should be looking at, and there is now more room for them under the 4-chart cap.

## Design rules

1. **Render at the highest available rung.** At rung 1a, use `show_widget` — call `read_me` with module `chart` before your first chart call if you haven't yet. At rung 1b, pass the same series, labels, caps, and palette to the host's visualization tool; the chart type and content are chosen by the table below, not by whatever that tool makes easiest. When the rung-1b renderer is a host-provided visualization *skill*, its instructions decide only the **carrier** — what is emitted and how the host picks it up; the chart type, series, labels, caps and palette are still chosen by the table below and the rules here, one visual per chart, in the positions the Response stack fixes, and nothing is emitted beyond what that skill's contract prescribes. When the rung-1b tool is a code-execution one, each chart is one figure drawn in that sandbox — same type, series, labels, caps and palette, with a title and axis labels in the profile's vocabulary — that the host displays inline; nothing in the prose links or names the file behind it, and no figure is drawn for a block the ladder renders as a table (the Key points block at 1b, per *Key points at rung 1b*, and every *Key observations* table). At rung 2, convey the same signal as a Markdown *Key observations* table (see *Chart fallback*). Never hand-build a chart as inline `<svg>` or an HTML card grid — that's the raw-HTML failure in *Chat rendering compatibility* (`SKILL.md`), and it is not a substitute for a missing tool at any rung.
2. **Match the profile:** PLAIN gets plain axis labels (*"Time waiting for disk"*, not `blk_read_time`); TECHNICAL gets concise technical labels with raw wait-event codes and raw field names paraphrased (*"Data-file reads"* not `IO:DataFileRead`, *"Cumulative disk-read time (s)"* not `blk_read_time`). Object names, GUC names, and PostgreSQL concepts stay intact in both profiles.
3. **One chart per metric family.** Don't cram everything into one chart.
4. **Colour — two palettes, picked by what the colour encodes.**

   **4a. Categorical wait-class palette — when the chart's dimension *is* the wait class.** In any wait-event / wait-class breakdown (the *Top wait events* bar, active-sessions-by-wait-event, the *Query details* wait breakdown, the real-time *active sessions by wait event*), colour each bar or segment by the **class of the wait**, not by how large it is — so the same class reads the same colour across every chart and every report:

   | Wait class | Tone | Covers (map the raw event to its class, then colour) |
   |---|---|---|
   | On-CPU / actively running | **green** | the `CPU` / running-on-CPU bucket — active, not waiting |
   | I/O — disk & WAL | **blue** | `IO:*` (DataFileRead/Write/Extend, WALWrite/Sync), buffer/WAL I/O — anything reading from or writing to storage |
   | Locks & blocking | **red** | `Lock:*` (relation, tuple, transactionid, extend), lock-manager `LWLock:*`, blocking chains |
   | IPC / parallelism | violet | `IPC:*` — parallel workers, message queues, background-worker coordination |
   | Client / network | slate-grey | `Client:ClientRead` / `ClientWrite` — app-side: active backends waiting on their client mid-request (idle sessions are never sampled) |
   | Other / background / idle | amber-grey | `Timeout:*`, `BufferPin:*` (`Buffer:BufferCleanup` on PostgreSQL 19), the buffer-content locks — `LWLock:BufferContent` and, on 19, `Buffer:BufferShared` / `BufferShareExclusive` / `BufferExclusive` (contention on a page already in memory: not I/O, not a heavyweight lock), `Activity:*`, `Extension:*`, and anything unmapped |

   When several events share a class, use distinct shades *within* that family (two I/O events → two blues). The three the user cares about most are the first three — **CPU green, I/O blue, locks red**. Translate the *labels* per profile as always; the colour keys off the underlying class, so resolve event → class first.

   **4b. Severity palette — when the colour encodes the *magnitude* of a single metric.** For system-metric lines/areas (CPU %, memory %, disk %), the *Key points* metric cards, and any single-series bar whose colour flags how alarming the value is: **green/blue = normal, amber/orange = elevated, red = critical**.

   **How the two reconcile.** One chart uses exactly **one** palette, keyed off its axis: axis *is* wait classes → 4a; colour is the severity of one metric → 4b. Never blend them on the same chart. They're designed to agree at the extremes — CPU's green and I/O's blue sit at the calm end, locks' red at the alarm end — so a chart never sends mixed signals. One consequence to note: on a wait-class breakdown a large **CPU** segment stays **green** (its class), *not* red. "High CPU → red" is a 4b rule for a CPU-magnitude chart only; it never recolours the CPU segment of a wait breakdown.
5. **Limit data points:** ≤10 bars on bar charts; sample line charts to ≤60 points over time.
6. **Empty-metrics carve-out (narrow).** If a tool returns literally empty metric arrays (no rows, no data, database was idle), skip the chart and say so in one sentence. Any data at all — a single row, a single metric, a single query — still gets a chart. "Small" ≠ "empty".

Placement follows the *Response stack* rule at the top of *Data visualization* — charts sit between the Key points widget and the textual summary, never ahead of Key points. For multi-tool analyses (e.g. Workload Analysis), group charts together in that slot and write the interpretation underneath. Cap at **4 charts per response** — if more would help, offer them as a follow-up option. The metric-cards *Key points* widget at the top of the analysis does **not** count against this cap; it's the headline block, not a chart.

