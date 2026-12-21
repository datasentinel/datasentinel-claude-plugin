# Datasentinel plugin for Claude

Datasentinel is a PostgreSQL observability and performance monitoring platform. DBAs and platform teams
use it to find out why a database is slow, and to fix it.

This plugin connects Claude to Datasentinel's public demo: 25 monitored PostgreSQL instances running CRM,
sales and monitoring workloads, with recurring incidents to investigate. No account or password needed:
connect and start asking.

## Try asking

- *"Which instance is under the most pressure right now, and why?"*
- *"What were the slowest queries on pg-sales-0616 today? Explain the worst plan."*
- *"What was blocked on pg-sales-0616 yesterday between 08:00 and 11:00? Who was the root blocker?"*
- *"Which tables on pg-crm-2031 need vacuuming?"*
- *"Generate a full performance report for pg-sales-0616, yesterday from 08:00 to 11:00."*

The included Datasentinel skill teaches Claude how a senior DBA investigates: where to look first, how to
read execution plans and wait events, and how to turn monitoring data into concrete fixes.

**The demo is read-only and shared.** Its servers belong to Datasentinel and run generated workloads. The
included connection reaches only the demo, never your databases.

**Use it on your own PostgreSQL.** Datasentinel runs on-premises or in your cloud: your metrics and query
texts are stored in your network, and Claude receives only what it reads to answer you. Start a free 60-day
trial at [datasentinel.io](https://www.datasentinel.io), then [connect your platform](#connect-your-own-platform).

## Install in Claude Code

**1. Install the plugin**

```text
/plugin marketplace add datasentinel/datasentinel-claude-plugin
/plugin install datasentinel@datasentinel
```

**2. Connect to the demo platform**

Run `/mcp`, select `plugin:datasentinel:datasentinel-demo` and choose **Authenticate**. The browser opens and Claude is
connected. If the Datasentinel login page appears, use the public demo account given in the
[sandbox documentation](https://docs.datasentinel.io/manual/ai-connector/test-with-the-sandbox-platform).

## Use

Ask in plain language, or use a command:

```text
/datasentinel:datasentinel help
/datasentinel:datasentinel instances
/datasentinel:datasentinel fleet
```

The help text shows the commands as `/datasentinel <command>`. That is the form for the skill
installed alone; with the plugin, the command is `/datasentinel:datasentinel`.

## Connect your own platform

```bash
claude mcp add --transport http --scope user datasentinel-<label> https://<your-datasentinel-host>/mcp
```

Keep the `datasentinel-` prefix, for example `datasentinel-production`: the skill finds the platforms by
this name. Then authenticate it in `/mcp` with your Grafana login and password.

From then on, the skill uses your own platform by default, and asks which one when you have several. The
demo stays available: ask *"show me the demo"*. Answers that come from it start with *"On the Datasentinel
demo"*. To remove the demo connection, disable it in `/mcp`.

## Remove the plugin

To sign out of the demo platform, run `/mcp`, select `plugin:datasentinel:datasentinel-demo` and choose
**Clear authentication**. Then, in a terminal:

```bash
claude plugin uninstall datasentinel@datasentinel
claude plugin marketplace remove datasentinel
```

Restart Claude Code afterwards. To keep the plugin installed but turned off, run
`claude plugin disable datasentinel@datasentinel` instead.

## Privacy and support

The plugin adds one connection, to `demo.datasentinel.io`. Claude sends it the parameters of each request,
such as an instance name, a time period or a query to explain, and receives monitoring data in return.

- [Privacy policy](https://www.datasentinel.io/privacy-policy)
- Support: [contact page](https://www.datasentinel.io/contact) or contact@datasentinel.io

## Structure

```text
.claude-plugin/plugin.json        plugin manifest
.claude-plugin/marketplace.json   lets this repository be added as a marketplace
.mcp.json                         connection to the demo platform
skills/datasentinel/              the Datasentinel skill
scripts/sync_skill.sh             refreshes the skill (Datasentinel maintainers)
SKILL_SOURCE                      release of the skill included here
LICENSE, NOTICE                   Apache License 2.0 and copyright notice
```

## Maintain

`skills/datasentinel/` is a copy of `datasentinel-skill`, a private repository of Datasentinel. Changes made
here would be lost at the next refresh: to report a problem or suggest an improvement, open an issue in this
repository.

For the maintainers, who have access to `datasentinel-skill`:

```bash
scripts/sync_skill.sh                      # latest origin/main
scripts/sync_skill.sh v2026-12-21T1015Z    # a given release
claude plugin validate .
```

`plugin.json` has no `version` on purpose: each commit pushed here is then a new version for users.
With a fixed `version`, they would receive nothing until it is changed.

## License

Copyright 2026 Datasentinel. This plugin, skill included, is licensed under the [Apache License 2.0](LICENSE).
The license covers this repository only, not the Datasentinel platform and agent. It gives no right to use the
Datasentinel name and logo beyond what its section 6 allows.
