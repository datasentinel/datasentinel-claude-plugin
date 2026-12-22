# Datasentinel plugin for AI assistants

Ask why a PostgreSQL database is slow, and get an answer based on its monitoring data. This plugin gives your
AI assistant the method of a senior DBA and access to Datasentinel, a PostgreSQL observability and performance
monitoring platform.

It works with Claude (Claude Code and the Claude apps), Cursor, Gemini CLI and Antigravity.

**What your assistant can do with it**

- **Analyze the workload:** see which instances are under pressure, and what is causing it
- **Troubleshoot performance:** find the root cause of a slowdown, in real time or in the past, and get concrete
  fixes
- **Tune SQL queries:** find the most expensive queries, understand their execution plans and improve them
- **Check database health:** spot maintenance, configuration, replication and server capacity problems
- **Write reports:** generate PDF or HTML performance reports to share
- **Answer product questions:** installation, prerequisites and settings, from the Datasentinel documentation

## See it now, no account needed

The plugin connects to a public demo: 25 monitored PostgreSQL instances with recurring incidents to
investigate. Ask your assistant what is wrong, who caused it and how to fix it. The demo is shared, its
monitoring data is read-only, and it contains synthetic data only.

Try asking:

- *"Which instance is under the most pressure right now, and why?"*
- *"What were the slowest queries on pg-sales-0616 today? Explain the worst plan."*
- *"What was blocked on pg-sales-0616 yesterday between 08:00 and 11:00? Who was the root blocker?"*
- *"Which tables on pg-crm-2031 need vacuuming?"*
- *"Generate a full performance report for pg-sales-0616, yesterday from 08:00 to 11:00."*

## Then try it on your own databases

The demo shows what your assistant finds on our databases. The trial shows what it finds on yours.

**[Start your free 60-day trial](https://www.datasentinel.io/contact?utm_source=claude-plugin)**

Datasentinel runs on-premises or in your cloud, so your metrics and query texts are stored in your network.
[Connect your platform](#connect-your-own-platform), and the same plugin works on your databases. Your
assistant receives only the data it reads to answer you.

## Install

The plugin adds two connections: `datasentinel-demo`, the demo platform, and `docs-datasentinel`, the
documentation. The documentation needs no sign-in. The demo asks for one the first time: the browser opens and
returns to your assistant by itself. If the Datasentinel login page appears, use the public demo account given in
the [sandbox documentation](https://docs.datasentinel.io/manual/ai-connector/test-with-the-sandbox-platform).

### Claude Code

```text
/plugin marketplace add datasentinel/datasentinel-ai-plugin
/plugin install datasentinel@datasentinel
```

Then run `/mcp`, select `plugin:datasentinel:datasentinel-demo` and choose **Authenticate**.

### Claude apps

In the Claude desktop app or on claude.ai, open **Plugins**, choose **Add**, then **Add marketplace**, and enter
`datasentinel/datasentinel-ai-plugin`. Install the **Datasentinel** plugin from it.

### Cursor

Install **Datasentinel** from the Cursor Marketplace once it is listed. Until then, copy the plugin into Cursor's
local plugin folder:

```bash
git clone https://github.com/datasentinel/datasentinel-ai-plugin ~/.cursor/plugins/local/datasentinel
```

### Gemini CLI

```bash
gemini extensions install https://github.com/datasentinel/datasentinel-ai-plugin
```

Then, in Gemini CLI, run `/mcp auth datasentinel-demo`.

### Antigravity

```bash
agy plugin install https://github.com/datasentinel/datasentinel-ai-plugin
```

## Use

Ask in plain language. In Claude Code, you can also use a command:

```text
/datasentinel:datasentinel help
/datasentinel:datasentinel instances
/datasentinel:datasentinel fleet
```

The help text shows the commands as `/datasentinel <command>`. That is the form for the skill
installed alone; with the plugin in Claude Code, the command is `/datasentinel:datasentinel`.

## Connect your own platform

If you don't have a platform yet, [start a free 60-day trial](https://www.datasentinel.io/contact?utm_source=claude-plugin).

Add your platform to your assistant as a remote MCP server, with the address `https://<your-datasentinel-host>/mcp`.
In Claude Code:

```bash
claude mcp add --transport http --scope user datasentinel-<label> https://<your-datasentinel-host>/mcp
```

Keep the `datasentinel-` prefix, for example `datasentinel-production`: the skill finds the platforms by
this name. Then sign in with your Grafana login and password. The steps for each assistant are in the
[AI Connector documentation](https://docs.datasentinel.io/manual/ai-connector).

From then on, the skill uses your own platform by default, and asks which one when you have several. The
demo stays available: ask *"show me the demo"*. Answers that come from it start with *"On the Datasentinel
demo"*. To stop using the demo, disable the `datasentinel-demo` connection in your assistant's MCP settings.

## Remove the plugin

**Claude Code:** to sign out of the demo platform, run `/mcp`, select `plugin:datasentinel:datasentinel-demo`
and choose **Clear authentication**. Then, in a terminal:

```bash
claude plugin uninstall datasentinel@datasentinel
claude plugin marketplace remove datasentinel
```

Restart Claude Code afterwards. To keep the plugin installed but turned off, run
`claude plugin disable datasentinel@datasentinel` instead.

**Gemini CLI:** `gemini extensions uninstall datasentinel`

**Other assistants:** remove **Datasentinel** from the assistant's plugin settings, or delete its folder.

## Privacy and support

The plugin adds two connections. Neither of them reaches your databases.

- **Demo platform**, `demo.datasentinel.io`: your assistant sends the parameters of each request, such as an instance
  name, a time period or a query to explain, and receives monitoring data in return.
- **Datasentinel documentation**, `docs.datasentinel.io`, hosted by GitBook: your assistant sends a search or a question
  about the product, and receives pages of the public documentation. No sign-in is needed. One of its tools can
  send feedback about the documentation to Datasentinel.

Your conversations, your prompts and the answers are processed by your assistant's provider, under its own
privacy policy.

HTML reports are saved on your computer and load the Chart.js library from `cdn.jsdelivr.net` when you open them.

- [Privacy policy](https://www.datasentinel.io/privacy-policy)
- Support: [contact page](https://www.datasentinel.io/contact) or contact@datasentinel.io

## Structure

```text
.claude-plugin/plugin.json        plugin manifest for Claude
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

Raise `version` with every release, in the four manifests: `.claude-plugin/plugin.json`,
`.cursor-plugin/plugin.json`, `gemini-extension.json` and `.antigravity-plugin/plugin.json`. Users receive an
update only when this number changes. A change to the connections goes in `.mcp.json`, and in the copies in
`.cursor-plugin/plugin.json`, `gemini-extension.json` and `mcp_config.json`.

## License

Copyright 2026 Datasentinel. This plugin, skill included, is licensed under the [Apache License 2.0](LICENSE).
The license covers this repository only, not the Datasentinel platform and agent. It gives no right to use the
Datasentinel name and logo beyond what its section 6 allows.
