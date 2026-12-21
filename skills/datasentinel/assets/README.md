# Assets

Two report templates live here, and they are **the same report in two formats**:

- **`report-template.html`** — the default. Interactive, charts, tabs, theme toggle. Needs a host that
  can write and present a file.
- **`report-template.md`** — the portable twin. Same sections, same rules, tables instead of charts.
  It is what the user asks for when the report has to travel — a ticket, a wiki page, a pull request,
  a chat message — and it is what the assistant produces when the host has no way to hand over a file
  at all.

Every rule in the HTML sections below about *content* — identifier suppression, profile vocabulary,
the verbatim statement and plan, finding numbering, recommendation structure, the empty-metrics
carve-out — applies to both. Only the *mechanics* differ, and the Markdown mechanics are in
*`report-template.md`* at the bottom of this file. **Which format to build is decided in `SKILL.md`**
→ *Interactive HTML report → Markdown report*; this file covers how to build each one once that
decision is made.

## Contents

- `report-template.html`
  - Structure · Custom tabs
  - Placeholders to replace at generation time
  - The statement and the plan
  - Recommendations
  - Profile awareness
  - Finding titles
  - Sections that don't exist in the data
- Generation procedure
  - Inputs · Steps · Constraints
- `report-template.md`
  - Structure · Charts become tables
  - Placeholders and markers
  - Delivery — file when you can, fenced block when you can't
  - Generation procedure · Constraints

## `report-template.html`

A self-contained interactive HTML report template. Single file, no build step,
no server required — Chart.js is loaded from a CDN.

### Structure

- **Banner** — report title, the report's scope (an instance name, or a
  cohort/fleet label — see `{{SCOPE_LABEL}}` / `{{SCOPE}}` below), window,
  profile, and a **light/dark
  theme toggle button** in the top-right corner. The report loads in
  **light theme by default**; the button switches to dark and back, and the
  user's preference is persisted in the browser's `localStorage` under the
  key `datasentinel-report-theme`, so re-opening the same file keeps the
  last choice.
- **Tabs** — a three-part layout:
  - **`Overview` (fixed, always first)** — KPI metric cards at the top,
    then the one-paragraph workload summary, then the two workload charts
    (`Active sessions over time` and `Top wait events`). That order is
    deliberate and is the **report** order, not the chat one: cards, verdict,
    then the visuals that evidence it. This is the landing page — everything a
    reader needs to grasp the situation in ~10 seconds lives here.
  - **Custom tabs (generator-decided, 1–4 recommended)** — added between
    Overview and the last tab depending on what the analysis produced.
    Inserted at the `CUSTOM_TABS_START` / `CUSTOM_TABS_END` marker in the
    nav and the matching `CUSTOM_PANELS_START` / `CUSTOM_PANELS_END` marker
    below it. See *Custom tabs* below for common ones.
  - **Recommendations tab (fixed, always last)** — priority-ordered list of
    concrete actions. Label is either `What to do` or `Recommendations` —
    pick whichever fits the analysis tone; real-time snapshots lean toward
    "What to do", post-mortem/workload reports lean toward "Recommendations".
    Injected via `{{RECOMMENDATIONS_TAB_LABEL}}` and `{{RECOMMENDATIONS_HEADING}}`.
- **Tab panels** — one `<section class="tab-panel" id="…">` per tab. Each
  panel's id must match its nav button's `data-target`. Cards inside hold
  charts, KPIs, tables, or prose.
- **Code blocks** — `<pre class="code-block">` for a verbatim SQL statement,
  `<pre class="code-block plan">` for execution-plan text, with an optional
  `<p class="code-gloss">` one-liner under either. Theme-aware, horizontally
  scrollable, whitespace preserved. A `<details class="sql-full">` variant
  embeds the full statement inside a table row. See *The statement and the
  plan* below — in a query-focused report these are **mandatory**, not
  decorative.
- **Charts** — rendered with Chart.js from a single `CHART_DATA` object
  injected into the page. Any key may be omitted; the render calls at the
  bottom of the script check for presence before drawing. Chart colors are
  pulled from the active theme's CSS variables (`--accent`, `--accent-2`,
  `--ok`, `--warn`, `--crit`, `--muted`, `--border`) and **re-rendered
  automatically when the theme is toggled** — do not hardcode hex values
  in chart configs.

### Custom tabs

The template keeps example panels (commented out) for the four most common
custom tabs — **Top queries**, **Query detail**, **Blocking**, and **System** —
inside the `CUSTOM_PANELS_*` markers. Uncomment and fill only the ones this specific
analysis produced; delete the rest. Add your own panels for analysis-specific
content (e.g. `Query detail` for a drill-down, `Tables` for table/index
hotspots, `Live sessions` for real-time snapshots, `PostgreSQL health` for
configuration/checkpoint data).

Rules of thumb for when to create a custom tab vs. fold content into Overview:

- **Blocking** — only when blocking was actually detected. If none, mention
  *"no blocking detected"* in the Overview summary prose and omit the tab.
- **Top queries** — always a custom tab when ranked query data exists (any
  number of queries). The generator decides on a case-by-case basis; there
  is no default. If there's only one notable query, consider a `Query detail`
  tab instead of a single-row "Top queries".
- **Query detail** — whenever the report is *about* a query, or one statement
  carries the analysis — a plan-only response (`references/analyses/plan.md`)
  included, where this tab *is* the report and the window line reads *as of
  HH:MM* because nothing was windowed. This is the tab that holds the verbatim
  statement and its execution plan; the example panel in the template is
  pre-wired for it.
  A report that drills into a query without this tab (or without those blocks
  folded into another panel) is incomplete — see *The statement and the plan*.
- **System metrics** — a dedicated tab when there's enough data to justify
  one (CPU/memory/I/O series over time). A single static reading can fold
  into Overview as a line of prose or an extra KPI.
- **Anything else** — if the content is one paragraph or one small table,
  leave it in Overview. If it's a chart + table + prose, give it a tab.

Keep the total tab count tight. 1–4 custom tabs is the sweet spot; beyond
that the report starts feeling like a dashboard rather than a report.

### Placeholders to replace at generation time

Text placeholders (simple string replacement):

- `{{REPORT_TITLE}}` — e.g. *"Workload analysis — pg-crm-3330@:9342"*. On `datasentinel-demo` the title opens with the demo label, in both formats: *"On the Datasentinel demo — Workload analysis — pg-crm-3330@:9342"* (`SKILL.md` → *The public demo platform*)
- `{{SCOPE_LABEL}}` / `{{SCOPE}}` — what the report covers. A single-instance report uses `Instance` / `pg-crm-3330@:9342`; a fleet ranking or cohort sweep uses `Cohort` / `CRM production — 4 instances` or `Scope` / `whole fleet — 12 instances`. **Never force a cohort into the singular**: menus offer the assistant-built report on many-instance results (`references/response-close.md` → *Which report options a menu carries*), so a report titled with one instance name it does not describe is a real outcome of the fixed singular, not a hypothetical
- `{{WINDOW}}` — e.g. *"14:00–15:00 local, 2026-04-08"*
- `{{PROFILE}}` — `TECHNICAL` or `PLAIN`, shown under the **Style** label (the label the session banner uses; the placeholder keeps its name)
- `{{AAS_AVG}}`, `{{AAS_PEAK}}`, `{{TOP_WAIT}}`, `{{BLOCKING_COUNT}}` — Overview KPI values. `{{AAS_AVG}}` is the window's total `samples` (the sum over every wait-event row) ÷ the number of 10 s buckets in it — window seconds ÷ 10, plus one — written as a whole-number estimate (`~13`, or `< 1` for a nonzero average below 0.5) — never `avg`, which is floored, and never with a decimal (`references/communication-style-core.md` → *Units and precision* → *Session counts*). `{{AAS_PEAK}}` is the dominant wait event's `max`, named for its event (`30 — WAL writes`): percentiles of different events do not sum, so the response carries no instance-level peak and the card says whose peak it is. The agent samples every 10 s, so both are session counts, not ten times them (`references/communication-style-core.md` → *Raw sample-count suppression*).
- `{{SUMMARY_PROSE}}` — the one-paragraph workload summary in Overview
- `{{TOP_QUERIES_BY}}` — the ranking metric (used only if a Top queries custom tab is present)
- `{{BLOCKING_PROSE}}` — short description (used only if a Blocking custom tab is present)
- `{{RECOMMENDATIONS_TAB_LABEL}}` — the last tab's button label: `What to do` or `Recommendations`
- `{{RECOMMENDATIONS_HEADING}}` — the last tab's card heading, typically the same text as the label
- `{{RECOMMENDATIONS_HTML}}` — the priority-ordered `<li>` entries (see *Recommendations* below)
- `{{GENERATED_AT}}` — timestamp

Structured placeholders:

- `{{CHART_DATA_JSON}}` — a JSON object, injected as-is. Shape:

  ```json
  {
    "aas":        { "labels": ["14:00","14:05",…], "values": [2, 3, …],    
                    "unit": "AAS" },
    "waits":      { "labels": ["CPU","IO:DataFileRead",…], "values": [42, 18, …],
                    "unit": "%", "colorVars": ["--wait-cpu","--wait-io",…] },
    "topQueries": { "labels": ["SELECT …","UPDATE …"], "values": [12.4, 8.1, …],
                    "unit": "GB", "log": true,
                    "valueLabels": ["12.4 GB", "8.1 GB", …] },
    "system":     {
      "labels": ["14:00","14:05",…],
      "series": [
        { "label": "CPU",       "values": [32, 41, …],   "unit": "%" },
        { "label": "Memory",    "values": [68, 69, …],   "unit": "%" },
        { "label": "Disk read", "values": [180, 240, …], "unit": "MB/s" }
      ]
    }
  }
  ```

  `unit` is **required on every dataset** — on `system`, on each series. `log`
  and `valueLabels` are optional and become required in the cases *Units, value
  labels and log scales* below spells out.

  Any key may be omitted — the renderer skips charts whose canvas isn't in
  the DOM or whose data key isn't in `CHART_DATA`. The canvas IDs
  `chart-aas` and `chart-waits` live in Overview by default; `chart-top-queries`
  and `chart-system` are wired up in the renderer but only render if the
  generator uncomments their example panels (or adds them to a custom tab).

  **Wait-class colours (`waits.colorVars`).** The wait-events chart is a
  *categorical wait-class breakdown*, so each bar is coloured by the **class of
  the wait, not its magnitude** — `references/visualization.md` → *Design rules → 4a*. Map every
  label in `waits.labels` to its class and emit a parallel `colorVars` array of
  CSS-variable names, one per bar:

  | Wait class | CSS variable | Tone |
  |---|---|---|
  | On-CPU / actively running | `--wait-cpu` | green |
  | I/O — disk & WAL | `--wait-io` | blue |
  | Locks & blocking | `--wait-lock` | red |
  | IPC / parallelism | `--wait-ipc` | violet |
  | Client / network | `--wait-client` | slate-grey |
  | Other / background / idle | `--wait-other` | amber-grey |

  These are **CSS variable names, not hex** — the renderer resolves them at draw
  time and re-resolves on theme toggle, so the categorical palette survives a
  light/dark switch (which is why hardcoded hex is still forbidden here). Both
  theme blocks define all six variables. If `colorVars` is omitted, bars fall
  back to a single accent colour. The same `--wait-*` variables apply to any
  other wait-class chart you add (e.g. a real-time *active sessions by wait
  event* bar).

  **Units, value labels and log scales (`unit`, `valueLabels`, `log`).** The
  report obeys *Units and precision* in `references/communication-style-core.md`
  the same way chat does, and these three fields are how the renderer is told
  what chat would have written in the axis label and on the bar:

  - `unit` — the scaled unit of `values` (`"GB"`, `"ms"`, `"%"`, `"MB/s"`,
    `"AAS"`). Rendered as the value-axis title and appended in tooltips. A
    tooltip never shows the raw conversion result: the renderer rounds it per
    the precision rules **for that unit** (`0.005859375` → `0.01 TB`, `62.9586`
    → `63 GB`, `2.34` → `2.3%`, `99.99` → `99.99%`, `0.05` → `0.05%`, `38.4` → `38 ms`,
    `22.4` → `22 s`, `2.6` → `3 AAS`, `0.09` → `< 1 AAS`), so `values` may carry the exact scaled number — which is
    one more reason `unit` is required: without it the tooltip can only apply
    the general ladder. Where the tooltip must read
    differently from that rounding — the composite `"8m 40s"`, or a comparison
    that keeps a second decimal — put the text in `valueLabels`. For a
    **duration** series `unit` is one numeric unit — `"ms"`, `"s"`, `"min"` or
    `"h"`, whichever keeps the largest value at least 1 and passes the `0.00`
    test below — and `values` are plain numbers in it (`520`, not `"8m 40s"`):
    a numeric axis cannot plot a composite. The composite form the chat rule
    prescribes goes in `valueLabels` on a bar series (`"8m 40s"`); on a line
    series the tooltip shows the axis unit (`520 s`) and the composite form
    belongs to the prose and tables around the chart. This is the one place
    the core rule's rejection of `520 s` does not apply — it is a chart-axis
    exception, stated in *Units and precision* → *Durations*.
    **Required on every dataset, the two default Overview charts included** —
    `aas` is `"AAS"`, `waits` is `"%"` — because the renderer only titles an
    axis it has a unit for, and a bare axis is the failure the rule below
    rejects. For a size, duration or rate the `values` are the *scaled* numbers
    in that unit, never raw bytes or raw milliseconds. On `system`, put `unit`
    on **each series** (a parent-level `unit` is accepted only as the default
    for series that omit it): CPU and memory are `"%"`, disk throughput is
    `"MB/s"`, and they must not share an axis. The renderer gives each distinct
    unit its own value axis — the first on the left, the second on the right —
    so one `system` chart carries **at most two units**. A third (say `ms` disk
    latency next to `%` and `MB/s`) means a second chart in the same tab, never
    a third series squeezed onto a scale that isn't its own.
  - `valueLabels` — one preformatted string per bar (`"2 TB"`, `"1 GB"`,
    `"8m 40s"`), drawn at the end of each bar and used as the tooltip text.
    **Required whenever the shared unit cannot show every nonzero value at two
    decimals** — the unit in which the largest value is at least 1 would print
    some nonzero value as `0.00`, i.e. a value that rounds to zero at two
    decimals (below 0.005 of the unit). `2 TB` next to `1 GB` fails that test,
    and so does `1 TB` next to `2 GB` (`0.002 TB`, a ratio of only 512); `1 TB`
    next to `6 GB` passes (`0.00586 TB` prints as `0.01 TB`). Apply the test to
    the formatted value, not to a ratio or a raw cutoff. That is the case
    where each label must carry its own unit so the reader takes the small bar
    from its label rather than its height. Optional
    otherwise (a duration series is a good candidate, since `"8m 40s"` reads
    better than `520`). Bar charts only.
  - `log` — `true` puts the value axis on a logarithmic scale. Set it together
    with `valueLabels` on any series that fails the `0.00` test above; it is
    what keeps the `1 GB` bar visible next to the `2 TB` one. A log axis cannot
    place zero, and a **measured zero is legitimate** (a ranked statement that
    generated no WAL, a table with no dead rows) — so keep the zero in the
    series, give it the label `"0 GB"` (or `"0"`), and leave `log: true`: the
    renderer detects a value ≤ 0, falls back to a **linear axis**, and the
    value labels keep every bar readable, the small ones and the zero alike.
    That is the lossless fallback for a **bar** series; never remove the zero
    row to keep the log axis. (A zero that is a *rounding* outcome is a
    different thing and is forbidden by *a nonzero value never rounds to zero*.)

    **Never on an `"AAS"` series.** A session series cannot fail the `0.00`
    test, because the renderer prints a nonzero value below 0.5 as `< 1`
    (*Session counts* in `references/communication-style-core.md`), so `log`
    is not set on it, and the renderer draws an `"AAS"` axis linear even if
    it is. Its `values` are the exact averages, never pre-rounded.

    **Line series** (`aas`, `system`, any time series you add) take `log` too,
    but not `valueLabels` — sixty labelled points is not a chart. On `system`,
    `log` goes on the series, and since series that share a unit share an axis,
    the axis is logarithmic only when every value of every series on it is
    above zero. With every
    value above zero the log axis is the lossless form on its own. With a
    measured zero the renderer falls back to linear exactly as for bars, and
    the small values would then be indistinguishable from the zero except on
    hover — so the generator **adds the series as a table in the same panel**,
    the `Read` / `Note` table `report-template.md` uses in place of every chart
    (same ≤60-point cap, sample down and say so). The chart shows the shape;
    the table carries the readings.

  A series that draws a nonzero value as a bar of zero height with no label, or
  an axis whose numbers have no unit, is the report-side failure of the width
  and precision rules — never drop the small bar to make the chart look tidy.

Table rows (optional, inject as HTML string):

- `tbody#tbody-top-queries` — rows of `<tr><td>rank</td><td class="sql expandable">…</td><td>metric</td><td>wait</td></tr>`
- `tbody#tbody-blocking` — rows of `<tr><td class="sql expandable">holder SQL</td><td class="sql expandable">waiters SQL</td><td>time</td></tr>`

  The query cell carries **both** renderings — the ~80-character snippet that
  keeps the table scannable, and the complete statement one click away:

  ```html
  <td class="sql expandable">
    <span class="snippet">SELECT o.id, o.customer_id FROM orders o WHERE o.status = $1 …</span>
    <details class="sql-full">
      <summary>Show full statement</summary>
      <pre class="code-block">SELECT o.id, o.customer_id, o.total_amount
  FROM orders o
 WHERE o.status = $1
 ORDER BY o.created_at DESC</pre>
    </details>
  </td>
  ```

  The `expandable` class is what stops the cell clipping its own `<details>`;
  without it the snippet's `nowrap`/`ellipsis` rules eat the disclosure link.
  Drop the `<details>` (and the `expandable` class, and the `snippet` wrapper)
  only when the full statement is over the length gate — then link the reader
  to the Query detail tab instead of pasting a 400-line statement into a row.

### The statement and the plan

> 🔑 **A report that analyses a query shows that query, and its plan, verbatim.**
> This is the report rendering of *Showing the query and the plan* in
> `references/communication-style-core.md` — read that section for the rule
> itself; this one covers the HTML mechanics. The report has *more* room than a
> chat reply, so "too long for chat" is not a reason to omit it here.

**Markup.**

```html
<div class="card">
  <h2>The statement</h2>
  <div class="subtitle">One of the three provenance captions below — never a fixed string.</div>
  <pre class="code-block">SELECT …</pre>
  <p class="code-gloss">One line of plain-language reading (mandatory for PLAIN).</p>
</div>

<div class="card">
  <h2>Execution plan</h2>
  <pre class="code-block plan">Limit  (cost=…)
  -&gt;  Seq Scan on orders o  (cost=…)</pre>
  <p class="code-gloss">Names the expensive node in plain language.</p>
</div>
```

**Rules that are easy to get wrong here:**

- **HTML-escape before injecting.** `<`, `>`, and `&` become `&lt;`, `&gt;`,
  `&amp;` — a plan tree is full of `->` arrows and a statement can contain
  `<=`, `<>`, or `&&`. Unescaped, the browser swallows part of the plan and the
  reader sees a plan with holes in it. This is the single most likely defect in
  this whole subsystem.
- **Never re-indent, re-wrap, or pretty-print.** The plan's tree structure *is*
  its leading whitespace; `pre.code-block` is `white-space: pre` and scrolls
  horizontally on purpose. The same reproduce-don't-rewrite rule as chat
  applies: placeholders (`$1`, `$2`) stay, tokens don't change, a statement the
  platform returned truncated is reported as truncated rather than completed.
- **Length gate, report-side.** SQL up to ~200 lines and plans up to ~150 lines
  go in whole — the block scrolls inside its own card, so a long statement costs
  the reader nothing. Past that, inject the relevant fragment or the costly
  branch, preceded by `<p class="code-excerpt-note">Extract of a 480-line
  statement — the join that dominates the cost.</p>`. An excerpt is always
  announced; never trim silently and never mid-token.
- **Captions follow provenance.** The statement's `subtitle` and each plan's
  heading say where the text came from; a caption that claims a capture or a
  window the report does not have is a false statement in the reader's hands.
  Three sources, three caption pairs:

  | Source of the text | Statement subtitle | Plan heading |
  |---|---|---|
  | Captured by the platform (a query analysis) | Exactly as captured. Parameter placeholders are the platform's. | Plan during the window |
  | Pasted by the user, run bare | The statement as pasted, with its literal values; any EXPLAIN wrapper removed. | Live plan of the pasted statement |
  | Captured text, generic plan | Exactly as captured. Parameter placeholders are the platform's. | Generic plan the planner would choose now |
  | Pasted by the user with `$n` bind markers, generic plan confirmed | The statement as pasted, with its bind markers; any EXPLAIN wrapper removed. | Generic plan the planner would choose now |

  The subtitle describes the *statement* and the heading describes the *plan*; a
  paste that carries bind markers is never captioned as carrying literal values, and
  a pasted statement is never captioned *exactly* as pasted — `references/analyses/plan.md`
  strips an `EXPLAIN` wrapper the user typed before the statement is built, so the
  block shows the statement, not the paste.

  A plan-only report has no captured plan and no window: one plan block, headed
  by its own row, and never *"captured while the query ran in this window"*.
- **Both plans when there are two.** A before/after across two windows, or a
  captured plan set against a live or generic plan, gets two `pre` blocks with a
  heading each — `Plan during the window` first, then the heading from the
  caption table that matches the path that produced the second plan; for two
  windows, first/second window — baseline first. One block alone proves nothing.
  A live plan appears only under the conditions of `references/analyses/plan.md` (decision in `SKILL.md` → *Live EXPLAIN — pasted SQL, or a generic plan on PostgreSQL 16+*).
- **Not a chart substitute, and not substituted by one.** A plan node table or
  a cost breakdown chart sits *alongside* the plan text, never instead of it.
- **Profiles.** TECHNICAL: the block plus the technical reading around it.
  PLAIN: the same block, plus the `<p class="code-gloss">` line naming what
  to look at in plain language — the block is not withheld from a PLAIN
  report, and the gloss is not optional in one. SQL keywords, object names, and
  plan node names stay verbatim inside the block in **both** profiles: the block
  is a quote of what the database did, so the jargon translation rules apply to
  the gloss and the surrounding prose, not to the quoted text.
- **Identifier suppression still holds.** Showing the statement is not licence
  to print `query_md5_id`, `plan_id`, or a PID next to it.

### Recommendations

The last tab holds a priority-ordered `<ol class="recommendations">`. Each
item is one action, most impactful first. The list auto-numbers via CSS, so
reordering the `<li>` entries renumbers them automatically.

Structure of each `<li>` — three parts, all mandatory (this is the report
rendering of *Recommendations — rationale, expected gain, impact order*
in `references/communication-style-core.md`; read that section for the rule
itself and the fallbacks when a gain can't be quantified):

```html
<li>
  <strong>The action, one sentence, imperative.</strong>
  The why (1–2 sentences): the mechanism by which this action removes the
  cost measured in this report, tying it to a specific finding — include
  the number (e.g. "ties to Finding 2") so the reader can jump back.
  <span class="gain">Expected gain: the improvement on a named axis,
  quantified from numbers already in the report; name the cost or risk
  here too when there is one.</span>
</li>
```

The `<span class="gain">` is styled by the template as a muted line under the
body text — don't drop it, and don't fold the gain into the why sentence.

Guidance for writing good recommendations:

- **Actionable, not descriptive.** *"Add an index on `orders(user_id)`"* — not
  *"The query is slow"*. The reader already read the findings; this tab is
  about what to do next.
- **Priority by impact × confidence** — the ordering rule from core, applied
  here. The first item is the one that moves the most database time, not the
  easiest or the first one found; the `Expected gain` lines make the ordering
  auditable, so if the gains don't descend down the list, either the order is
  wrong or a gain is mis-sized. Items that only tie back to an observation
  with nothing to act on don't belong in this tab at all.
- **Tie each item back to a specific finding.** Keeps the recommendations
  grounded in the evidence rather than generic DBA advice.
- **Never ship an unsized gain.** *"Improves performance"* is not a gain.
  Quantify from the report's own numbers, bound it (*"at most the 22% this
  query carries"*), or name the measurement that will confirm it after the
  change. Never invent a figure.
- **PLAIN profile** — write in plain language, no raw metric names or
  wait-event codes (same rules as chat findings). **TECHNICAL** — technical
  vocabulary is fine, but still keep each recommendation one concrete action.

### Profile awareness

The template is profile-agnostic at the markup level. The labels, axis titles,
wait-event names, query snippets, and prose are all supplied by the generator
and must pass the jargon rules in the active profile file (`references/communication-style-technical.md` or `references/communication-style-plain.md`). A
PLAIN report should never end up with raw `pg_stat_*` or wait-event codes
in the injected strings.

**One deliberate exception: the contents of a `pre.code-block`.** A quoted
statement or execution plan is evidence, not prose — it stays verbatim in both
profiles, keywords, object names and node names included. The plain-language
obligation is discharged by the `code-gloss` line under the block, not by
rewriting the quote (see *The statement and the plan*).

**Infrastructure metrics — the same restriction as chat.** When the active
profile is PLAIN, data from `get_system_metrics`, `get_postgresql_metrics`,
`get_postgresql_stat_io`, and `get_replication_metrics` is rendered as a
**verdict**, never as a measurement — exactly as in chat. The rule and its three
severity ladders live in `references/communication-style-plain.md` →
*Infrastructure metrics — verdict, not measurement*; read it before generating a
PLAIN report that touched any of those tools.

The report is where this leaks most easily, because it has more surfaces than a
chat reply and each one is filled from a different place in the generator:

- **KPI cards / Overview tiles** — a card reading `CPU 94%` or `Lag 47 s`
  reintroduces precisely the number chat suppressed. Use the verdict as the
  value: `Database server — heavily loaded`.
- **`CHART_DATA`** — the ban is on the data, not the widget. **Omit the series
  entirely**; don't ship it with translated axis labels, and don't fall back to a
  table of the same values. A host-CPU line in a downloadable file is as much a
  precise analysis as one in chat.
- **Custom tabs and panels** — a *Host* or *Replication* tab has no
  developer-facing content once its numbers are removed. Don't emit the tab;
  fold its verdict into the relevant finding instead.
- **Recommendations tab** — infrastructure rows follow the escalation carve-out
  in `references/communication-style-core.md` → *Recommendations — rationale,
  expected gain, impact order*: name who to raise it with, give a qualitative
  gain, and lead with the developer-side action where one exists.

**DBA-owned operations — the same restriction as chat.** A PLAIN report never
proposes a maintenance or administration operation — no `pg_repack` or
`REPACK`, manual `VACUUM` / `ANALYZE`, `REINDEX`, configuration change, or session termination —
in any finding card, Recommendations row, or gain block, named or paraphrased.
The rule and its rendering live in `references/communication-style-plain.md`
→ *DBA-owned operations — escalate, never instruct*; run its pre-send scan over
the report content before writing the file, exactly as over a chat reply.

A TECHNICAL report is unaffected — full numbers, full charts, all tabs.

### Finding titles

Every finding rendered in the report — whether as an Overview card, a section
heading, or a sub-card inside a tab — is titled with a **`Finding <N> — <short label>`**
prefix, where `<N>` is the finding's position (1, 2, 3, …) in the report, numbered
in the order they appear. Examples: `Finding 1 — Blocking scenarios`,
`Finding 2 — CPU-heavy SELECT`, `Finding 3 — Cache miss spike at 14:18`.

The numbering matches the chat findings (see
`references/communication-style-core.md` → *Findings and recommendations — the
mandated shape per profile*), so the user can cross-reference a chat finding and
the same finding in the exported report by number — both are ordered
most-impactful-first, so the numbers line up.

Note the PLAIN chat heading is the **bare number** (`### 2 — Blocked UPDATE`);
the **report** is what carries the `Finding ` noun — in both formats, the HTML
card title and the Markdown `###` heading alike — because a report has Overview
tiles, a Recommendations list and cross-references that need to name it. Chat is
the surface that drops the noun. The number is the anchor everywhere.

| | Chat | HTML report |
|---|---|---|
| PLAIN | numbered sections: `### <N> — <label>`, unlabelled observation, a two-column `Why it matters \| What to do` table, `> ### Expected gain`, closing `---` | the same parts as a `Finding <N> — <short label>` card, the same two-column table, closing with a `.finding-gain` block — the HTML card needs no rule (its border draws the boundary); the Markdown report keeps the `---` |
| TECHNICAL | a `### Key findings` section, one `#### <N> — <headline>` sub-block per finding (`Evidence \| Action` table, closing `> ### Expected gain` blockquote) | the report's own section layout |

**The PLAIN findings shape is the same on both surfaces** — same parts, same
order, same labels — so a report card carries the same two-column table, and is not
a place to flatten the findings set into one table, drop the gain block, or restore
the retired `What is happening` label above the observation. The differences are the title prefix, the markup, and the closing `---` — which the Markdown report keeps and the HTML card drops, its border already drawing that boundary.

**The `Expected gain` block in a report card** renders as the template's
`.finding-gain` callout — an accent-bordered, tinted block that closes the card:

```html
<div class="finding-gain">
  <div class="finding-gain-label">Expected gain</div>
  Per-call time should fall <strong>from seconds to milliseconds</strong>, and
  most of the <strong>40% share</strong> should disappear.
</div>
```

One per finding card, always last inside it, never merged across findings and
never dropped — a card whose finding has nothing to act on still closes with a
block saying what it recovers with. This is distinct from `<span class="gain">`,
which belongs to the Recommendations tab's `<li>` items.

### Sections that don't exist in the data

If a custom section has no meaningful data, omit both its nav button and its
panel — don't render an empty tab. The two fixed tabs (Overview and
Recommendations) are always present; for Overview, if a specific chart has no
data, remove the chart's entire card wrapper rather than leaving an empty
`chart-wrap` behind (the renderer skips the canvas, but an empty card still
takes up vertical space).

---

## Generation procedure

This is the full step-by-step for building an HTML report from in-session data. `SKILL.md` owns the *when* (explicit user request only) and the 🔇 silence contract; this section owns the *how*.

### Inputs

Use only data already fetched in the current session for the instance and window at hand — workload, top queries, blocking, system metrics, PostgreSQL metrics, top tables, current sessions, current blocking, whichever have been collected. If a section the user wants isn't covered by existing data, ask whether to run the extra call first; don't synthesise numbers.

### Steps

1. **Load the template.** Call `view` on `assets/report-template.html`, then on this `assets/README.md` (you're reading it — re-read in-context to confirm the placeholder contract and `CHART_DATA` shape). Do this every time; don't rely on memory across sessions.

2. **Pick which custom tabs to include.** The template has two fixed tabs (Overview first, Recommendations last) plus a custom-tab insertion region marked by `CUSTOM_TABS_START`/`CUSTOM_TABS_END` in the nav and `CUSTOM_PANELS_START`/`CUSTOM_PANELS_END` below. Leave Overview and the last tab in place unconditionally, then decide which custom tabs this analysis justifies. Quick rules (full version under *Custom tabs* above):
   - **Top queries** → custom tab only when the analysis produced a ranked query list.
   - **Blocking** → custom tab only when blocking was actually detected. If the window was clean, mention *"no blocking detected"* in the Overview summary and omit the tab.
   - **System metrics** → custom tab when there's enough data to justify one (CPU/memory/I/O series); otherwise a one-line note in Overview.
   - **Anything else** (query detail, tables, live sessions, PostgreSQL health, …) → custom tab when the content warrants its own page (chart + table, or a dedicated drill-down); otherwise fold into Overview.

   Keep 1–4 custom tabs as the sweet spot. Each custom tab needs both a `<button data-target="…">` inside the nav markers **and** a matching `<section class="tab-panel" id="…">` inside the panel markers — the two IDs must match. The template ships with the three common custom panels (Top queries, Blocking, System) as commented-out templates inside the panels region; uncomment and fill the ones you need, delete the ones you don't.

3. **Fill the text placeholders.** Always-required: `{{REPORT_TITLE}}`, `{{SCOPE_LABEL}}`, `{{SCOPE}}`, `{{WINDOW}}`, `{{PROFILE}}`, the Overview KPI values (`{{AAS_AVG}}`, `{{AAS_PEAK}}`, `{{TOP_WAIT}}`, `{{BLOCKING_COUNT}}` — or other KPIs if the analysis isn't a workload one, in which case swap the `kpi-grid` cards), `{{SUMMARY_PROSE}}` (the Overview workload summary), `{{RECOMMENDATIONS_TAB_LABEL}}` (`What to do` for real-time snapshots, `Recommendations` for post-mortem/workload reports), `{{RECOMMENDATIONS_HEADING}}` (usually the same text as the label), `{{RECOMMENDATIONS_HTML}}` (see step 6), and `{{GENERATED_AT}}`. Conditional (fill only if the matching custom tab is present): `{{TOP_QUERIES_BY}}`, `{{BLOCKING_PROSE}}`. Full placeholder contract is in *Placeholders to replace at generation time* above.

   Apply the active profile's language rules to every string you inject (titles, axis labels, legend entries, tooltips, table headers, prose). For PLAIN, run the jargon scan from `references/communication-style-plain.md` — no raw wait-event codes, no `pg_stat_*` names, no MCP tool names. For TECHNICAL, paraphrase raw wait-event codes and raw API field names into DBA-spoken form (*"WAL writes"* not `LWLock:WALWrite`, *"cumulative disk-read time"* not `blk_read_time`); keep PostgreSQL concepts, GUC names, and object names (tables, indexes, schemas) intact.

4. **Build `CHART_DATA`.** Construct the JSON described under *Placeholders* above from the data you have. Omit any key whose underlying section isn't in the report. Keep data points within the same caps as inline charts (≤10 bars, ≤60 points on time series). Scale every size and duration series before injecting it and set `unit`; on any bar series whose shared unit would print a nonzero value as `0.00` also set `log: true` and supply `valueLabels` — *Units, value labels and log scales* above.

5. **Inject the table rows.** For `tbody#tbody-top-queries` and `tbody#tbody-blocking`, build `<tr>` rows using the same identifier rules as the rest of the skill: short SQL snippets, never `query_md5_id` or PIDs (see *Technical identifier suppression* in `references/communication-style-core.md`). Trim the visible snippet to around 80 characters at a word boundary — and attach the **full statement** to the cell as a `<details class="sql-full">` block (markup under *Table rows* above), so the table stays scannable while the real SQL remains one click away.

5b. **Show the statement and the plan verbatim** whenever the report analyses a specific query — the `Query detail` panel, or the equivalent blocks folded into another card. Escape the text, preserve its whitespace, add the `code-gloss` line for PLAIN, announce any excerpt. Full rules under *The statement and the plan* above; this step is not optional in a query-focused report.

6. **Build the Recommendations list.** The last tab is mandatory on every HTML report — it's where the reader goes after scanning the Overview. Fill `{{RECOMMENDATIONS_HTML}}` with `<li>` entries in **priority order (most impactful first)**, using the structure from *Recommendations* above: each item opens with `<strong>The action, imperative.</strong>` on its own line, followed by 1–2 sentences of why, tied back to a specific finding by its short label (*"addresses the blocking scenario above"*). Every item is **actionable** — a concrete thing to do (*"Add an index on `orders(user_id)`"*), not a restatement of the problem (*"The query is slow"*). Keep to 2–6 items; beyond that, the priority signal gets diluted. For PLAIN profile, the same plain-language rules apply here as in the chat findings.

7. **Write the file to the workspace** (`/home/claude/` or the equivalent working directory for the environment) using a descriptive filename that includes **scope and window** — the instance name for a single-instance report, a slugged cohort label for a fleet or cohort one, matching whatever `{{SCOPE}}` says. E.g. `datasentinel-workload-pg-crm-3330-1400-1500.html`, or `datasentinel-fleet-crm-production-1400-1500.html`. Never invent an instance name to fill the slot on a multi-instance report; the Markdown route uses the same convention. **One file, nothing beside it** — the template embeds its own styles and pulls Chart.js from the CDN, and it references no local images, so there is no asset folder to copy and nothing to resolve relative to the HTML. If you find yourself looking for a logo or a stylesheet to ship alongside the report, stop: the report is self-contained by design (see *Constraints* below).

8. **Present the file** using the appropriate file-sharing tool for the environment (`present_files` when available). Before the tool call, write nothing — no chart inventory, no section list, no "here's what's in it", no previewing of the data the report is about to render. The data was just fetched and is about to be visible inside the file; narrating it in chat is duplication. After the tool call, one short handover sentence is enough (e.g. *"Report ready — open the file to explore it."*; on `datasentinel-demo`, *"On the Datasentinel demo: report ready — open the file to explore it."*). Do not summarise contents either before or after; the user will open it themselves.

### Constraints

- **Single file, no build step.** Everything — markup, styles, chart data, rendering code — stays in one `.html` the user can open directly or email.
- **Chart.js from CDN is fine** (`cdn.jsdelivr.net`). No other external dependencies. No `fetch` calls to Datasentinel, no MCP calls embedded in the page. `localStorage` is used by the built-in light/dark theme toggle to remember the user's choice across reopens — that's the only permitted storage, and the only thing that may live there is the theme key (`datasentinel-report-theme`).
- **Empty-metrics carve-out applies** (see *Design rules* in `references/visualization.md`). If a section's data is literally empty, drop the section; if it has a single data point, keep the chart.
- **Don't conflate it with the PDF.** When both are offered, be explicit: the PDF is the server-side Datasentinel report (a formal document, download link valid 7 days); the HTML is built from the in-session data (interactive, local file, reflects the current analysis verbatim).

---

## `report-template.md`

The portable twin of the HTML report: one Markdown file, no charts, no scripts, no theme — the same
analysis in a form that survives being pasted into a Jira ticket, a Confluence page, a pull request
description, or a chat message. It is also the **only report format that works on a host with no file
mechanism at all**, which is the failure it primarily exists to fix.

> 🔑 **Same report, different mechanics.** Everything in *The statement and the plan*,
> *Recommendations*, *Profile awareness*, *Finding titles* and *Sections that don't exist in the data*
> above governs this format too — those sections are about content, and the content is identical.
> Where they describe HTML markup, use the Markdown equivalent from the table below. Nothing in this
> section relaxes a rule stated up there; if the two ever appear to disagree, the rule up there wins
> and the disagreement is a bug here.

### Structure

The HTML report's tab shell flattens into headings, in the same order. Overview first,
Recommendations last, generator-decided sections in between — a tab becomes an `##` section, and the
"is this worth its own tab?" test becomes "is this worth its own section?", answered by the same
rules under *Custom tabs*.

| HTML report | Markdown report |
|---|---|
| Banner with scope / window / style / theme toggle | `#` title plus one bold metadata line, same scope-aware label — no theme, nothing to toggle |
| `Overview` tab (fixed, first) | `## Overview` — Key points table, the summary, then the chart sections as tables — same order as the tab |
| KPI metric cards | a two-column `Metric \| Value` table |
| Chart.js canvas | a Markdown table with a `Read` or `Note` column (see *Charts become tables*) |
| Custom tabs (1–4) | `##` sections between Overview and Recommendations, delimited by `<!-- SECTION_*_START/END -->` markers in the template |
| `Finding <N> — <label>` card | `### Finding <N> — <label>` heading, same elements, plus the closing `---` the HTML card does not need |
| `.finding-gain` callout | the `> ### Expected gain` blockquote, exactly as in chat |
| `pre.code-block` / `pre.code-block.plan` | a fenced `sql` block and a plain fenced block |
| `<details class="sql-full">` inside a table cell | a `### Full statement — <rank>` subheading **below** the table, one per query worth expanding |
| Recommendations tab (fixed, last) | `## Recommendations` (or `## What to do`) — a numbered list |
| `<span class="gain">` | an italic `*Expected gain: …*` line closing the list item |

### Charts become tables

There is no chart mechanism in a Markdown file, so **every visual is a table** — this format is a
rung-2 document by construction, and that is not a degradation to apologise for in the prose. Build
each table from `references/chart-examples.md`, which already holds the worked fallback shapes per
profile; the same caps apply as for an inline chart (≤10 rows for a ranking, ≤60 points on a time
series — sample down and say so rather than pasting 300 rows).

**Keep the `Read` / `Note` column.** It is what replaces the signal a bar length or a slope carried,
and dropping it turns an interpretable chart into a wall of digits. *"Spike — investigate"* next to
`91` is the whole point of the row.

> 🛑 **Make every value cell-safe before it goes in a row.** (The general rule governing every
> table in the skill is `references/communication-style-core.md` → *Always prefer Markdown tables over
> prose*; this is its report-side expansion — edit both together.) A Markdown table is delimited by
> characters that appear in real data, so a value pasted in raw can silently restructure the table:
>
> - **Pipes** — escape every `|` in a cell as `\|`. A code span does **not** protect it: PostgreSQL's
>   `||` concatenation operator in a query snippet is the common case, and it turns one row into three
>   columns. This is the defect most likely to ship, because the snippet looks correct in the source and
>   only the rendered table is wrong.
> - **Newlines** — a table row is one line. Collapse any newline inside a value to a single space; a
>   multi-line SQL snippet is a one-line snippet in a table, with the full statement in a fenced block
>   below (which is where it belongs anyway).
> - **Backticks** — a code span is closed by the first backtick run as long as its opener, so a span
>   must be **longer than the longest run in the value**, not simply doubled: a value containing ` `` `
>   needs three. If the value also starts or ends with a backtick, add one space just inside each
>   delimiter (Markdown strips exactly that pair). When counting starts to feel fiddly, take the
>   fallback instead — drop the code span for that cell and leave the value bare. A cell without
>   monospace is a cosmetic loss; a cell with a broken span corrupts the row.
>
> Escaping is a **rendering** fix, never a content one: the escape characters exist so the reader sees
> the value the platform returned. Never rewrite a statement, round a number, or trim an object name to
> make a row parse. The same applies to any Markdown table this skill emits, chat included — it is
> stated here because this format is *all* tables.

❌ **Forbidden in this file: raw HTML of any kind** — no `<details>`, no `<br>`, no `<script>` or
`<style>`, no inline styling to recover a layout Markdown won't do. Also forbidden: ASCII-art charts
and image links. This is not a stylistic preference; it is `SKILL.md` → *Render-mode ladder* rung 4,
which confines HTML to the downloadable `.html` report and nowhere else. A Markdown report that
renders as tag soup in a Jira ticket has failed at the one job it exists for.

### Placeholders and markers

Same `{{PLACEHOLDER}}` convention as the HTML template. The `<!-- SECTION_*_START -->` /
`<!-- SECTION_*_END -->` pairs delimit the optional sections, and the comment blocks inside the
template are **instructions to the generator**, not report content.

> 🛑 **The generated file contains no `{{`, no `SECTION_` marker, and no instruction comment.** Fill
> every placeholder or delete the block that holds it; delete both markers of every section you keep;
> delete every instruction comment. Unlike HTML — where a stray comment is invisible in the browser —
> a leftover marker here is *visible text* the moment the report is pasted into Slack, a plain-text
> field, or a diff. Grep the finished file for `{{` and for a comment opener before presenting it.
>
> **The sweep looks for leftovers, not for `<`.** A less-than sign is ordinary report content — `<1 ms`
> in a KPI cell, `<>` in a quoted statement, `->` in a plan — and none of it is HTML. What must not
> survive is an unfilled `{{…}}`, a `SECTION_*` marker, an instruction comment, or an actual HTML tag.
> Never alter a measurement or a statement to satisfy this check; if a value reads like markup, the
> value is right and the check is what needs reading correctly.

### Delivery — file when you can, fenced block when you can't

1. **The host can write and present files** → write `datasentinel-<analysis>-<scope>-<window>.md`, where
   `<scope>` is the instance name for a single-instance report and a slugged cohort label for a
   multi-instance one (`crm-production`, `fleet`)
   alongside where the HTML report would have gone, and present it with the same file-sharing tool.
   Same naming convention, same one-sentence handover after the tool call.
2. **The host cannot** → emit the whole report **inside a single fenced `markdown` block** in the
   response. The fence is not decoration: it makes the report copyable as source (which is what a
   ticket or a wiki page needs), and it marks the content unambiguously as *a document*, not as chat
   prose. That distinction is load-bearing — the report surface takes report shapes, and a TECHNICAL
   `### Headline` block or a `Finding <N> — ` heading appearing loose in a chat turn is a layout
   error. Inside the fence it is correct.

> 🛑 **Size the wrapper fence from the inside out — inner fences first, then the wrapper.** Both steps
> are mandatory and the order matters, because step 2 can only be right once step 1 is:
>
> 1. **Each block fence is sized in step 6** against the content it quotes (see *Generation procedure*
>    step 6). Do that before thinking about the wrapper — a wrapper sized against fences that are
>    themselves broken is still a broken report.
> 2. **The wrapper is longer than every fence now in the finished report.** Count the longest backtick
>    run in the whole document and use at least one more: with the standard template that is a
>    **four-backtick** wrapper around three-backtick blocks, and five if step 1 pushed any block to four.
>
> Get step 2 wrong and a three-backtick wrapper is closed by the *first* `sql` block; everything after
> that spills into the chat turn as loose prose, which breaks the copyable document, scatters
> report-shaped headings into a chat response, and can swallow the next-step menu into a later fence.
>
> **Both failures are silent** — all the text is present, so nothing looks missing until you read where
> each block ended up. And neither is ever fixed from the content side: **the fence grows to fit the
> statement; the statement is never trimmed, re-indented or re-quoted to fit the fence.**

**The next-step menu still follows**, in both cases — a report handover is explicitly covered by the
closing-block invariant. It goes *after* the file presentation or *after* the closing fence, as
ordinary chat prose, and it is never inside the fence.

### Generation procedure

1. **Load both files.** `view` on `assets/report-template.md`, then this `assets/README.md`
   end-to-end. Every time — the HTML procedure's no-memory rule applies here for the same reason.
2. **Decide the sections**, using the *Custom tabs* rules above. Delete the `SECTION_*` blocks you
   don't need, markers included.
3. **Fill the header and Overview** — title, instance, window, profile, generated-at, the Key points
   table, then the summary slot, then the chart tables. That is the same order the HTML report's
   Overview tab uses: **the summary sits directly under Key points and above the visuals**. It is the
   one place a report departs from the chat *Response stack* (`SKILL.md`), where the summary is block 4
   and follows the charts — a report is read top-to-bottom by someone who wants the verdict first, so
   it leads with the paragraph. Don't carry the report order back into a chat response, and don't
   "correct" the report to the chat order. `{{SUMMARY_HEADING}}` is `Headline` for TECHNICAL — 3–5 prose
   sentences, one per line, no bullets, no tables — and `Summary` for PLAIN, one paragraph.
   `### Key findings` is the *chat* slot and never appears in a report. Apply the active profile's
   jargon rules to every string, exactly as step 3 of the HTML procedure requires.
4. **Render each chart as a table**, per *Charts become tables* — and run the cell-safety pass (`\|`
   for every pipe, newlines collapsed) on every value before it goes in a row, here and in the query
   and blocking tables further down.
5. **Write the findings** — `### Finding <N> — <label>`, numbered in the same order as the chat
   findings, in the active profile's shape (the two variants are both in the template; keep one).
   Every finding closes with its `> ### Expected gain` blockquote.
6. **Show the statement and the plan** whenever the report analyses a specific query — mandatory,
   same rule and same length gate as the HTML report. Markdown has one genuine advantage here: fenced
   blocks need **no escaping**, so the `->` arrows and `<>` operators that are the HTML report's most
   likely defect simply can't break. Never re-indent to compensate.

   **Size each fence against what it quotes.** A fence is closed by the first line in its body holding
   a backtick run at least as long as the fence itself — so three backticks are right for almost every
   statement, but a dollar-quoted body, a SQL comment, or a plan node carrying ` ``` ` closes the block
   early and dumps the rest of the statement into the report as prose. **Count the longest backtick run
   in the content and open with at least one more.** This applies to **both** delivery routes: a `.md`
   file has no wrapper to hide behind, so a mis-sized block fence is broken there too — it is not a
   route-2 concern.
7. **Write the recommendations** — numbered, priority-ordered, 2–6 items, each closing with its
   italic gain line.
8. **Sweep the file** for surviving placeholders, `SECTION_*` markers, instruction comments and HTML
   tags — not for every `<` — then deliver it by route 1 or route 2 above. On route 2, size the outer
   fence from the longest backtick run in the finished report before you emit it.

### Constraints

- **One file, plain Markdown, no assets.** Nothing to copy alongside it, nothing to resolve relative
  to it, no CDN — which is exactly why it survives a paste into a system that allows none of those.
- **Empty-metrics carve-out applies** (`references/visualization.md` → *Design rules*): a section
  whose data is literally empty is deleted; a section with one data point keeps its table.
- **It is not a chart fallback.** "The host has no inline chart tool, so I'll build the Markdown
  report" is the same forbidden move as building the HTML one for that reason, and it is worse here
  because the output looks so much like the rung-2 table that *was* the correct answer. No inline
  chart tool → a rung-2 table **in the response**, not a document. See `SKILL.md` → *Chat rendering
  compatibility*.
- **Don't conflate it with the PDF or the HTML.** Three outputs, three sentences: the PDF is generated
  server-side by Datasentinel (formal, download link valid 7 days, one instance); the HTML is built here from
  session data (interactive, charts, tabs, a local file to open); the Markdown is the same report as
  the HTML in a form you can paste anywhere.
