# {{REPORT_TITLE}}

**{{SCOPE_LABEL}}:** {{SCOPE}} · **Window:** {{WINDOW}} · **Style:** {{PROFILE}} · **Generated:** {{GENERATED_AT}}

<!-- `{{SCOPE_LABEL}}` / `{{SCOPE}}` is what the report covers, and it is not always
     one instance: `Instance` / `pg-crm-3330@:9342` for a single-instance analysis,
     `Cohort` / `CRM production — 4 instances` or `Scope` / `whole fleet — 12 instances`
     for a fleet ranking or a subsystem sweep, which menus do offer this report on.
     Never name one instance a multi-instance report doesn't describe. -->

> Built from the data analysed in this session. This is not a Datasentinel platform export — for that, ask for a PDF report.

---

## Overview

### Key points

| Metric | Value |
|---|---|
| Average active sessions | {{AAS_AVG}} |
| Peak active sessions | {{AAS_PEAK}} |
| Dominant wait | {{TOP_WAIT}} |
| Blocking scenarios | {{BLOCKING_COUNT}} |

<!-- Swap these four rows for the KPIs the analysis actually produced — the labels are
     workload defaults, not a fixed set. Values follow the active profile's vocabulary,
     and a PLAIN report carries infrastructure readings as verdicts, never numbers. -->

### {{SUMMARY_HEADING}}

{{SUMMARY_PROSE}}

<!-- The summary sits **directly under Key points and above the chart tables** — the
     report order, matching the HTML report's Overview tab, where the same paragraph
     sits between the KPI cards and the charts. This is the one place the report
     departs from the chat *Response stack* (`SKILL.md`), where the summary is block 4
     and follows the visuals: a report is read top-to-bottom by someone who wants the
     verdict first, so it leads with the paragraph and lets the tables evidence it.
     The chat rule is unchanged — don't carry this order back into a chat response.
     TECHNICAL: `### Headline`, 3–5 prose sentences, one per line, no subheadings, no
     bullets, no tables. PLAIN: `### Summary`, the one-paragraph summary.
     The report surface takes the report shape — `### Key findings` is the chat slot and
     does not belong here. See the active profile file. -->

### Active sessions over time

| Time | Active sessions | Note |
|---|---|---|
| {{T1}} | {{AAS_1}} | {{NOTE_1}} |
| {{T2}} | {{AAS_2}} | {{NOTE_2}} |

### Top wait events

| Wait event | Share of activity | Read |
|---|---|---|
| {{WAIT_1}} | {{WAIT_1_SHARE}} | {{WAIT_1_READ}} |
| {{WAIT_2}} | {{WAIT_2_SHARE}} | {{WAIT_2_READ}} |

<!-- Every chart in the HTML report becomes a table here — this file is a rung-2
     document by construction. Same caps as an inline chart: ≤10 rows for a ranking,
     ≤60 points on a time series (sample down and say so in the Note column).
     The `Read` / `Note` column is what replaces the visual signal a bar length
     carried; it is not optional padding. Empty-metrics carve-out applies: a section
     with no data is deleted, a section with one data point keeps its table. -->

---

## Findings

<!-- PLAIN shape — one block per finding, most impactful first. The two-column
     table pairs each impact with the action that addresses it; add or remove rows to
     match the finding. A finding with nothing to act on is a one-row table whose right
     cell says so. These placeholders are **finding-scoped** — `{{FINDING_WHY_n}}` /
     `{{FINDING_ACTION_n}}` — and are not the `{{WHY_n}}` / `{{ACTION_n}}` of the
     Recommendations list at the bottom of this file: row 2 of Finding 1 has nothing to do
     with recommendation 2. Fill the two sections independently.
     The gain stays outside the table, in its blockquote below, and a `---`
     closes the section — with a blank line above it, or it is parsed as a heading
     marker for the line before rather than a rule. -->

### Finding {{N}} — {{FINDING_LABEL}}

{{OBSERVATION}}

| Why it matters | What to do |
|---|---|
| {{FINDING_WHY_1}} | {{FINDING_ACTION_1}} |
| {{FINDING_WHY_2}} | {{FINDING_ACTION_2}} |

> ### Expected gain
>
> {{EXPECTED_GAIN}}

---

<!-- TECHNICAL shape — same heading, the Evidence | Action table in place of the
     two labelled parts, same closing gain blockquote:

### Finding {{N}} — {{FINDING_HEADLINE}}

| Evidence | Action |
|---|---|
| {{EVIDENCE}} | {{ACTION}} |

> ### Expected gain
>
> {{EXPECTED_GAIN}}

-->

<!-- Findings are numbered in the same order as the chat findings, so a reader can
     cross-reference by number. Both report formats carry the `Finding ` noun in the
     heading — the Recommendations list points back to it. -->

---

<!-- SECTION_TOP_QUERIES_START -->
## Top queries by {{TOP_QUERIES_BY}}

| Rank | Query | Share of DB time | Calls | Avg latency |
|---|---|---|---|---|
| 1 | `{{QUERY_1_SNIPPET}}` | {{Q1_SHARE}} | {{Q1_CALLS}} | {{Q1_AVG}} |
| 2 | `{{QUERY_2_SNIPPET}}` | {{Q2_SHARE}} | {{Q2_CALLS}} | {{Q2_AVG}} |

### Full statement — rank 1

```sql
{{QUERY_1_FULL}}
```

<!-- The snippet in the table is trimmed to ~80 characters at a word boundary; the full
     statement follows below the table under its own `###` subheading, one per query
     worth expanding. No `<details>` and no other HTML — the HTML report has a
     collapsible cell, this file has a subheading, and the destinations this format
     exists for (tickets, wikis, chat) render no HTML anyway.
     Escape every `|` in a snippet as `\|` and collapse newlines to spaces before the
     value goes in the row — a code span does NOT protect a pipe, and `||` in a query
     splits the row into extra columns. Escaping only; never edit the statement itself.
     Never print `query_md5_id`, `plan_id`, or a PID. -->
<!-- SECTION_TOP_QUERIES_END -->

<!-- SECTION_QUERY_DETAIL_START -->
## Query detail

### The statement

{{STATEMENT_CAPTION}}

```sql
{{STATEMENT}}
```

{{STATEMENT_GLOSS}}

### Execution plan

{{PLAN_CAPTION}}

```
{{PLAN}}
```

{{PLAN_GLOSS}}

<!-- Mandatory whenever the report analyses a specific query — see *The statement and
     the plan*. `{{STATEMENT_CAPTION}}` and `{{PLAN_CAPTION}}` come from the caption
     table under *Captions follow provenance* in `assets/README.md` — captured text
     ("Exactly as captured…" / "Plan during the window"), a pasted statement run bare
     ("The statement as pasted, with its literal values; any EXPLAIN wrapper removed." / "Live plan of the pasted
     statement"), a generic plan of captured text ("Exactly as captured…" / "Generic
     plan the planner would choose now"), or a generic plan of a paste carrying bind
     markers ("The statement as pasted, with its bind markers; any EXPLAIN wrapper removed." / the same generic heading);
     never a caption that claims a capture, a window, or literal values the report
     does not have. Reproduce, don't rewrite: no
     re-indenting, no pretty-printing, no completing a statement the platform
     returned truncated. The gloss line is mandatory for PLAIN and useful for
     TECHNICAL; the fenced text itself stays verbatim in both profiles. Two plans
     (before vs after across two windows, or captured vs a live or generic plan) get
     two fenced blocks with a caption each, baseline first. Length gate: SQL to ~200
     lines and plans to ~150 go in whole; past that, excerpt the costly branch and
     announce it in a line above the fence.
     Size each fence against its content: three backticks suit almost every statement,
     but a dollar-quoted body or a comment containing a longer backtick run closes the
     block early — count the longest run inside and open with at least one more. The
     fence grows to fit the statement, never the reverse. -->
<!-- SECTION_QUERY_DETAIL_END -->

<!-- SECTION_BLOCKING_START -->
## Blocking

{{BLOCKING_PROSE}}

| Holder | Waiters | Wait time |
|---|---|---|
| `{{HOLDER_SNIPPET}}` | `{{WAITER_SNIPPET}}` | {{BLOCK_TIME}} |

<!-- Include this section only when blocking was actually detected. A clean window
     gets one line in the Overview summary instead, and this section is deleted.
     Both SQL cells follow the same escaping rule as the Top queries table: `\|` for
     every pipe, newlines collapsed to spaces. -->
<!-- SECTION_BLOCKING_END -->

<!-- SECTION_SYSTEM_START -->
## System metrics

| Time | CPU % | Disk read MB/s | Disk write MB/s | Note |
|---|---|---|---|---|
| {{T1}} | {{CPU_1}} | {{READ_1}} | {{WRITE_1}} | {{SYS_NOTE_1}} |

<!-- PLAIN profile: this whole section is deleted. Host CPU, memory, I/O and
     replication readings are rendered as a verdict inside the relevant finding
     ("Database server — heavily loaded"), never as a table of measurements — a
     number in a downloadable file is as precise an analysis as one in chat. -->
<!-- SECTION_SYSTEM_END -->

---

## {{RECOMMENDATIONS_HEADING}}

1. **{{ACTION_1}}**
   {{WHY_1}}
   *Expected gain: {{GAIN_1}}*

2. **{{ACTION_2}}**
   {{WHY_2}}
   *Expected gain: {{GAIN_2}}*

<!-- `{{RECOMMENDATIONS_HEADING}}` is `What to do` for a real-time snapshot and
     `Recommendations` for a post-mortem or workload report — same choice as the HTML
     report's last tab. This section is mandatory and always last before the footer.
     Priority order, most impactful first, 2–6 items. Each item opens with the action
     as an imperative sentence in bold, then 1–2 sentences of why that names the
     finding it addresses ("ties to Finding 2"), then the gain on its own line. Never
     ship an unsized gain, and never fold the gain into the why sentence. This is the
     list-item gain — distinct from the `> ### Expected gain` blockquote that
     closes each finding. -->

---

*Generated by the Datasentinel skill from session data · {{GENERATED_AT}}*
