# Datasentinel Skill

An agent skill for the Datasentinel PostgreSQL monitoring platform.

This package contains the skill only — `SKILL.md` plus its `references/` and `assets/`. It drives
the Datasentinel MCP server, which you configure separately in your MCP client.

It is written for **any AI assistant that supports skills** — a directory containing a `SKILL.md`
that the assistant loads on demand. The skill itself is plain Markdown with no client-specific code,
so the only thing that varies between assistants is where you put it and how you invoke it. Where a
step below differs by client, check your assistant's own documentation for the equivalent.

## Installation

The skill is distributed as a directory (or a zip of that directory) named `datasentinel`. Put it
under a skills folder your assistant reads:

```text
# Available in every session, for the current user
<skills-folder>/datasentinel/SKILL.md

# Or scoped to one project, where the assistant supports project-level skills
<project>/<skills-folder>/datasentinel/SKILL.md
```

Assistants differ in where that folder lives — Claude Code, for example, reads `~/.claude/skills/`
for personal skills and `<project>/.claude/skills/` for project ones. Substitute the path your
assistant uses.

The directory name (`datasentinel`) is what the skill is invoked by, so keep it as-is whatever the
parent folder is called.

### Installing as an archive

Some clients take a skill as an uploaded zip rather than a directory on disk. The zip you receive
for those clients has a single top-level `datasentinel/` directory holding `SKILL.md`, `references/`
and `assets/` — that directory is the invocation name, exactly as with a folder on disk, so upload
the zip as-is rather than re-packing its contents.

## Configuring the MCP server

The skill is inert without a reachable Datasentinel MCP server. Add the connection wherever your
client keeps its MCP configuration — a config file it reads at startup, a project-level `.mcp.json`,
or a CLI command it provides for the purpose.

What matters is not the file format but three values: the **server name**, the **SSE transport**, and
the **URL** of your platform.

The name is not free-form. Use exactly `datasentinel` for a single connection, or
`datasentinel-<label>` when you configure several (see below) — the skill finds and lists platforms by
that pattern, so a variation like `datasentinelprod` is never discovered.

MCP standardises the protocol, not the file each host keeps its servers in. The JSON below is the shape
used by clients that take JSON; a client configured through TOML or its own UI wants those same three
values expressed in its own schema rather than this block copied verbatim:

```json
{
  "mcpServers": {
    "datasentinel": {
      "type": "sse",
      "url": "http://<datasentinel-host>:14000/sse"
    }
  }
}
```

Each client keeps its own MCP configuration, so a server configured in one assistant is not
automatically available in another — expect to repeat this per client.

Several platforms can be configured side by side by naming them `datasentinel-<label>` (e.g.
`datasentinel-production-paris`); the `platforms` command lists them and the skill asks which one to
use. The public demo (`datasentinel-demo`) is left out of that question as soon as a platform of your own
is connected; ask for it by name (*"show me the demo"*). Each one is authenticated on its own by the assistant, with the same Grafana login;
the public demo platform (`datasentinel-demo`) needs no account.

## Usage

**Just ask in plain language** — *"why was prod-db slow between 2 and 3pm yesterday?"* — and the
skill routes to the right analysis on its own. This works in any assistant that loaded the skill.

Where your client supports slash commands, the same analyses are reachable directly as
`/datasentinel <command>`; elsewhere, naming the command in a sentence does the same job
(*"datasentinel workload on prod-db"*).

```
help               → full usage guide (commands, examples, notes)
version            → the skill's version stamp
status             → platform health (no token needed)
platforms          → list configured Datasentinel platforms
whoami / token     → your session at a glance, or how to authenticate
instances          → list monitored PostgreSQL instances
ash                → session load (Average Active Sessions) over a window
fleet              → rank instances or a cohort by load
io                 → I/O-bound drill-down
wal                → WAL volume, checkpoints, slow commits        (TECHNICAL profile)
query              → single-query deep-dive (stats, waits, execution plan)
explain            → live plan of pasted SQL, or a generic plan on PostgreSQL 16+
tables             → table and index health: bloat, seq scans, unused indexes, planner statistics
config             → parameter-set review and what changed        (TECHNICAL profile)
system             → host CPU, memory, swap, load                 (TECHNICAL profile)
maintenance        → live VACUUM / index-build / ANALYZE progress
diag               → broad diagnosis when you don't know what's wrong
replication        → standby lag, WAL backlog, paused replay      (TECHNICAL profile)
locks              → historical lock contention and blocking chains
compare            → compare two time windows
current-sessions   → live session snapshot
current-blocking   → live blocking sessions
annotations        → monitoring gaps and flatlines
prove <N>          → prove a finding: evidence, reasoning, alternatives, verdict
report <type>      → generate a PDF report
```

Available report types: `full`, `workload`, `top-queries`, `query`.

## Features

- **Two communication profiles** — TECHNICAL (full PostgreSQL vocabulary) and PLAIN (plain language with impact and action steps), resolved automatically from your Datasentinel user role (`data admin` → TECHNICAL, `developer` → PLAIN) and switchable at any time (*"switch to plain language"*, *"switch to technical"*)
- **Historical analysis** — workload, top queries, blocking chains, replication, table/index health, WAL and checkpoint behaviour, configuration and parameter drift, PostgreSQL and system metrics for any past time window
- **Real-time snapshots** — live sessions, blocking, maintenance progress, and live execution plans (requires real-time access on your account)
- **Provable findings** — ask *"prove finding 2"* (or just *"how do you know that?"*) and the skill justifies the claim: the evidence and where it came from, the reasoning step by step, the competing explanations it ruled out, and what the data does **not** establish. It will tell you when a finding it made does not hold
- **Charts wherever they render** — interactive charts in assistants that can draw them inline, equivalent Markdown tables in those that can't; the analysis is the same either way
- **PDF reports** — server-generated via MCP for sharing
- **Interactive HTML reports** — built in-session from query results, self-contained single file with light/dark theme, no build step required
- **Markdown reports** — the same report as a single portable file, tables instead of charts, ready to paste into a ticket, a wiki page or a pull request (and the format used automatically where the assistant can't hand over a file)
- **Sign in once, in your browser** — the assistant authenticates the Datasentinel connection itself (OAuth): the login page opens the first time it is needed, the assistant keeps the session alive afterwards, and no token, login or password ever passes through the conversation or a file

## Requirements

- An AI assistant that supports skills and can connect to MCP servers
- A Datasentinel platform with the MCP server enabled and reachable from your machine
- Agent 4.0.0 or later on the monitored instances, with the `datasentinel_analytics` helper deployed per database (both ship together), for the full set of readings: bloat estimates, planner statistics and live execution plans. Older agents work; the assistant says so once when it settles on such an instance
- A Datasentinel account (your Grafana login and password) on a platform with the MCP add-on enabled; the public demo platform (`datasentinel-demo`) needs no account. `help`, `platforms` and `version` work without signing in; for everything else the skill spells out the sign-in steps for your assistant whenever they are needed
