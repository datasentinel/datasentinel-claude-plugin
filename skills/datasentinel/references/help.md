# Datasentinel skill — usage guide

This file is the source for what the `help` command shows the user. Render it for them
(translated into the locked response language, and keep it scannable). It is **user-facing**, so
follow the usual output rules — plain language, no raw tool or `pg_stat_*` names, no internal IDs.
The *Charts vs tables* note below is written in a conditional form that is true at either rung; keep
it that way when `help` is shown cold, because `help` resolves nothing. Once the session has resolved
its rung (`SKILL.md` Step 2c), state the session's **current declared mode** instead — the banner's
Charts row, or the latest charts-switch confirmation if one came after it — interactive charts when
it is On, Markdown tables when it is Off (see the *Render-mode ladder* in `SKILL.md`). A `help` run
after *"no charts"* says tables even though Step 2c resolved rung 1. Trim sections that don't apply (e.g. omit the real-time commands if the user already lacks
real-time access), but when shown cold, present the full guide.

**Profile-conditional rows.** If the profile has already been resolved to **PLAIN** in this
session, omit the `system`, `replication`, `wal`, and `config` rows from the command table below —
those analyses are TECHNICAL-only (`SKILL.md` → *Infrastructure metrics — PLAIN-profile restriction*). If the profile is
**not yet resolved** — `help` needs no token, so it usually isn't — show the full table. Hiding
commands from someone who may well be a TECHNICAL-profile user is the worse error, and a PLAIN-profile user who runs one
of them gets a redirect rather than a refusal. Never annotate the rows with the restriction or
mention profiles in the rendered help: silently omitting four rows is the whole behaviour.

---

## What this does

Datasentinel monitors your PostgreSQL fleet. Through this assistant you can check platform health,
list monitored instances, investigate what was happening on a database over any time window, look at
live activity, and generate analytics reports — all in plain conversation.

## How to use it

Two ways, mix freely:

- **Run a command:** `/datasentinel <command>` — e.g. `/datasentinel status`.
- **Just ask in your own words:** *"why was prod-db slow between 2 and 3pm yesterday?"* — the
  assistant picks the right analysis. No command needed.

With no command, `/datasentinel` opens a short interactive menu.

## Commands

| Command | What it does | Example |
|---|---|---|
| `help` | Show this usage guide | `/datasentinel help` |
| `version` | Show which version of the skill you're running (no login needed) | `/datasentinel version` |
| `status` | Platform/service health (no login needed) | `/datasentinel status` |
| `platforms` | List the Datasentinel platforms you can connect to (no login needed) | `/datasentinel platforms` |
| `whoami` (or `token`) | Your session at a glance: platform, identity, privilege, real-time access, token kind and expiry, skill version and folder, profile, language, charts — or how to authenticate when the connection isn't signed in | `/datasentinel whoami` |
| `instances` | List the PostgreSQL instances you can see | `/datasentinel instances` |
| `ash` | Session-load (Average Active Sessions) for one instance over a window | `/datasentinel ash` |
| `fleet` | Rank many instances / a cohort by load — find where to look first | *"which databases are busiest in production?"* |
| `io` | I/O-bound drill-down for one instance | *"is prod-db disk-bound right now?"* |
| `wal` | Why the write-ahead log is large or commits are slow, and which statements cause it | *"why is WAL so large on prod-db last night?"* |
| `query` | Deep-dive on one SQL query (stats, waits, captured execution plan) | *"analyse the slowest query on crm-db this morning"* |
| `explain` | Live execution plan of a statement you paste, or the generic plan of a captured query on PostgreSQL 16+ (needs real-time access) | *"what plan does this get on crm-db: SELECT …"*, *"what would the planner choose now for that query?"* |
| `tables` | Table/index health: bloat, sequential scans, unused indexes, planner statistics | *"any missing indexes on orders-db last 24h?"* |
| `config` | Review an instance's settings, or find out what changed on it and when | *"audit the configuration of prod-db"*, *"what parameters changed last night?"* |
| `system` | Host resources (CPU, memory, swap, disk) and whether PostgreSQL is the cause | *"is the host for billing-db CPU-bound?"* |
| `maintenance` | Live progress of VACUUM / index builds / ANALYZE (needs real-time access) | `/datasentinel maintenance` |
| `diag` | Something's wrong and you don't know why — broad diagnosis, then drill down | *"prod-db is slow, find out what's wrong"* |
| `replication` | Replication health — standby lag, backlog, paused replay | *"is the replica of crm-db lagging?"* |
| `locks` | Lock contention over a past window — who blocked whom, on what | *"what was blocking on orders-db at 2am?"* |
| `compare` | Compare two time windows — did it get worse, and what changed | *"is today worse than yesterday on prod-db?"* |
| `current-sessions` | Live sessions right now (needs real-time access) | `/datasentinel current-sessions` |
| `current-blocking` | Live blocking chains right now (needs real-time access) | `/datasentinel current-blocking` |
| `annotations` | Monitoring health — explain gaps or flatlines in the data | *"why is there a hole in the metrics around 3am?"* |
| `prove <N>` | Prove a finding already stated — evidence, reasoning, alternatives, verdict | `/datasentinel prove 1` |
| `report <type>` | Generate a PDF report | `/datasentinel report full` |

## Reports

`report <type>` produces a downloadable PDF (link valid 7 days). Types:

- `full` — instances + queries + server + workload
- `workload` — session-history overview
- `top-queries` — top SQL by a chosen metric
- `query` — deep-dive on one query

You can also ask for a report built from the analysis you're looking at, in either of two formats:

- **Interactive HTML** (charts + tabs, opens in a browser) — *"give me an HTML report for that period."*
- **Markdown** (same report, tables instead of charts, ready to paste into a ticket, a wiki page or a
  pull request) — *"give me that as Markdown"* or *"something I can paste into Jira."*

## Example prompts

- *"check the platform status"*
- *"list my instances"*
- *"what do we monitor in production?"* (inventory, not an analysis — no time window)
- *"do a full analysis of prod-db-01 between 14:00 and 15:00 yesterday"*
- *"which instances in the CRM cohort are busiest this week?"*
- *"what's running on billing-db right now?"* (live)
- *"is anything blocking on orders-db at the moment?"* (live)
- *"generate a full PDF report for prod-db-01 for last night 22:00–23:00"*

## Good to know

- **You sign in once, in your browser.** The Datasentinel connection is authenticated by the
  assistant you are using (Claude Code, Claude.ai, Cursor, Copilot, …): the first time it is used,
  the Datasentinel login page opens and you sign in with your Grafana login and password. After
  that the assistant keeps the session alive by itself; you are asked to sign in again only after a
  long idle period. Ask *"how do I authenticate?"* at any time to get the steps for your assistant.
  If several platforms are configured, each is authenticated on its own, with the same login.
  The public demo platform (`datasentinel-demo`) needs no account: the browser opens and returns
  by itself.
- **The demo steps aside for your own platform.** Once a platform of yours is connected, it is used
  by default; ask *"show me the demo"* to go back to the demo. Answers that come from the demo start
  with *"On the Datasentinel demo"*.
- **The assistant never asks for credentials or a token.** Your login and password go only to the
  Datasentinel login page in your browser, never into the conversation. What the assistant reaches
  is your own Datasentinel monitoring data — the same data the web interface shows you — with your
  own access rights.
- **Time windows.** For historical analyses the assistant confirms the start/end time (≤ 24 hours).
  Times are read in your local zone unless you say they're UTC. Live commands need no window.
- **Real-time commands** (`current-sessions`, `current-blocking`, `maintenance`, `explain`) require real-time
  access on your account; if you don't have it, they're unavailable and won't be offered.
- **Charts vs tables.** In a client that can draw charts — interactive widgets, a code sandbox whose
  plots appear in the reply, or any other visualization capability it provides — you get charts, and
  metric cards where the client can draw those too (otherwise the key points open the answer as a
  table, above the charts). Where it genuinely can't,
  you get the same information as Markdown tables. What decides it is the client's drawing ability,
  not whether you're at a terminal: a command-line client that can render a chart gets charts. Say
  *"text only"* any time to switch to tables everywhere.
- **Which version is this?** `version` prints the skill's version stamp and nothing else — it does not
  check for a newer one.
- **Your monitoring agent's version.** When the assistant settles on an instance for an analysis, it
  mentions, once, an agent older than 4.0.0: assistant use is designed for 4.0.0 or later, and the
  update is when the `datasentinel_analytics` helper the release ships with gets deployed — it is what
  the storage-waste (bloat) estimates, the planner statistics and live query plans need. That is advice
  for your operator; the assistant never updates or installs anything itself, and it says nothing
  about it on the instance list.
- **Language.** Reply in whatever language you write in — the assistant follows it.
- **One step at a time.** The assistant stops after each result and offers relevant next steps; it
  won't run a chain of analyses without you choosing.
