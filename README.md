# Datasentinel plugin for Claude

Ask why a PostgreSQL database is slow, and get an answer based on its monitoring data. This plugin gives
Claude the method of a senior DBA and access to Datasentinel, a PostgreSQL observability and performance
monitoring platform.

**What Claude can do with it**

- **Analyze the workload:** see which instances are under pressure, and what is causing it
- **Troubleshoot performance:** find the root cause of a slowdown, in real time or in the past, and get concrete
  fixes
- **Tune SQL queries:** find the most expensive queries, understand their execution plans and improve them
- **Check database health:** spot maintenance, configuration, replication and server capacity problems
- **Write reports:** generate PDF or HTML performance reports to share

## See it now, no account needed

The plugin connects to a public demo: 25 monitored PostgreSQL instances with recurring incidents to
investigate. Ask Claude what is wrong, who caused it and how to fix it. The demo is shared, its monitoring data
is read-only, and it contains synthetic data only.

Try asking:

- *"Which instance is under the most pressure right now, and why?"*
- *"What were the slowest queries on pg-sales-0616 today? Explain the worst plan."*
- *"What was blocked on pg-sales-0616 yesterday between 08:00 and 11:00? Who was the root blocker?"*
- *"Which tables on pg-crm-2031 need vacuuming?"*
- *"Generate a full performance report for pg-sales-0616, yesterday from 08:00 to 11:00."*

## Then try it on your own databases

The demo shows what Claude finds on our databases. The trial shows what it finds on yours.

**[Start your free 60-day trial](https://www.datasentinel.io/contact?utm_source=claude-plugin)**

Datasentinel runs on-premises or in your cloud, so your metrics and query texts are stored in your network.
[Connect your platform](#connect-your-own-platform), and the same plugin works on your databases. Claude
receives only the data it reads to answer you.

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

If you don't have a platform yet, [start a free 60-day trial](https://www.datasentinel.io/contact?utm_source=claude-plugin).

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

The plugin adds two connections. Neither of them reaches your databases.

- **Demo platform**, `demo.datasentinel.io`: Claude sends the parameters of each request, such as an instance
  name, a time period or a query to explain, and receives monitoring data in return.
- **Datasentinel documentation**, `docs.datasentinel.io`, hosted by GitBook: Claude sends a search or a question
  about the product, and receives pages of the public documentation. No sign-in is needed. One of its tools can
  send feedback about the documentation to Datasentinel.

HTML reports are saved on your computer and load the Chart.js library from `cdn.jsdelivr.net` when you open them.

- [Privacy policy](https://www.datasentinel.io/privacy-policy)
- Support: [contact page](https://www.datasentinel.io/contact) or contact@datasentinel.io

## Structure

```text
.claude-plugin/plugin.json        plugin manifest
.claude-plugin/marketplace.json   lets this repository be added as a marketplace
.cursor-plugin/plugin.json        the same plugin for Cursor
gemini-extension.json             the same plugin for Gemini CLI
.antigravity-plugin/plugin.json   the same plugin for Antigravity
mcp_config.json                   Antigravity's copy of the two connections
.mcp.json                         connections to the demo platform and the documentation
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

Raise `version` in `.claude-plugin/plugin.json` with every release: users receive an update only when this
number changes.

## License

Copyright 2026 Datasentinel. This plugin, skill included, is licensed under the [Apache License 2.0](LICENSE).
The license covers this repository only, not the Datasentinel platform and agent. It gives no right to use the
Datasentinel name and logo beyond what its section 6 allows.
