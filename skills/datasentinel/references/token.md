# Authenticating the connection (Step 2b)

This file owns **Step 2b** of `SKILL.md`: what to tell the user when the Datasentinel connection needs
authentication, and how to answer any question about tokens, connecting, or authenticating. The rest
of Step 2 — the identity check (2a), the MCP add-on gate, the render rung and the banner (2c) — lives
in `SKILL.md`.

> 🛑 **Load this file, in full, before any reply that asks the user to authenticate or answers a
> question about tokens or authentication.** The triggers are listed in `SKILL.md` → Step 2b; they all
> mean "display the instructions below for the user's host", never "mention that authentication is
> needed" and never "answer from memory".

**How authentication works.** The Datasentinel MCP server is protected by OAuth 2.1. The host
application authenticates the connection once: it opens the Datasentinel login page in the user's
browser, the user signs in with their **Grafana login and password** — on that page, and nowhere
else — and the host receives an access token that it holds and refreshes by itself. Every tool call
then carries that token automatically. **This skill never sees the token, never asks for it, never
stores it, and never passes it**: tools take no token argument, there is no cache file, and no shell
command is involved. The user is asked to sign in again only when the host's refresh token expires
after a long idle period, or when an administrator revokes it.

**What to display.** Pick the row for the user's host (ask which host they are using only if it is
genuinely unknown), translate the prose into the session language locked in Step 0, and keep
commands, menu names and URLs literal:

| Host | How to authenticate |
|---|---|
| **Claude Code** | Run `/mcp`, select the Datasentinel server, choose **Authenticate**. The browser opens the Datasentinel login page; sign in with your Grafana login and password. On a server without a browser (SSH), run `claude mcp login <server-name> --no-browser`: it prints the URL to open on another machine and accepts the redirect URL pasted back into the terminal. |
| **Claude.ai, Claude Desktop, Claude mobile** | Open *Settings → Connectors*, find the Datasentinel connector and choose **Connect** (or **Reconnect**). The login page opens in a pop-up; sign in with your Grafana login and password. |
| **Cursor, GitHub Copilot, Codex CLI, Gemini CLI, Windsurf and other IDE or CLI clients** | Use the client's own MCP login command or its *Authenticate* / *Connect* action for the Datasentinel server (for example `codex mcp login <server-name>`, or the sign-in prompt shown next to the server). The browser opens the same Datasentinel login page. |
| **Microsoft 365 Copilot / Copilot Studio** | Ask the question that needs Datasentinel and select **Sign in** on the card Copilot shows; the login page opens in a pop-up. Signing out is under *Chat settings → Agents*. |
| **Headless or automated client** (a script, an agent on a server, CI) | An administrator obtains a long-lived Datasentinel access token from the platform (the platform's setup guide explains how; it is minted with a chosen lifetime and can be revoked) and configures it as the `Authorization: Bearer` header in the client's MCP settings. Nothing is done in the conversation. |

**The public demo platform — no account, no login.** `datasentinel-demo` is Datasentinel's public
demo (whatever prefix the host adds: `plugin:datasentinel:datasentinel-demo`, `claude.ai
datasentinel-demo`). It signs every visitor in to one shared, read-only account by itself: the user
starts the sign-in exactly as in the row for their host, the browser opens and returns on its own,
and no login page is shown. So when the connection concerned is this one, to authenticate or already
working, give the row's steps **without its login-page and login-and-password words**, and say that
no Datasentinel account is needed.

- **Only this name.** Every other `datasentinel-*` connection is a customer platform and keeps the
  table as written. When the demo and another platform both need signing in, name each one with its
  own instructions.
- **If the user reports that a login page did open**, there are two possibilities; give both. Either
  the demo's automatic sign-in is not active at that moment: its public login is on the page *Test
  with the sandbox platform* of the Datasentinel documentation, where the demo is called the sandbox
  (name the page, never invent a URL). Or the connection is their company's own platform under the
  same name: they sign in with their own Grafana login and password. Never supply, guess or ask for
  credentials in the conversation.

> ❌ **Forbidden for `datasentinel-demo`, unless the user reported a login page (the bullet above):**
> *"Sign in with your Grafana login and password."* A visitor trying the demo has neither, and reads
> it as "I need an account first", which is where they stop.

Close with one sentence saying that once the sign-in is done, you will run the check again — and do
so when the user says it is done (Step 2a; a new call after a change of state, not a retry).

**When the connection is already working**, the same table is instructions, not a request: display
it, then say the current connection is working and that `whoami` shows who the session is connected
as. Do not re-run the identity check and do not block on a reply.

> ❌ **Forbidden, whatever the wording of the request:** asking the user to paste a token; asking for a
> username, a password, or a login in the conversation; offering to obtain a token with `curl` or any
> HTTP call; proposing an environment variable, a config-file edit, or a shell snippet as a way to
> authenticate from this skill; answering *"how do I get a token?"* with the former two-option block
> (UI button / `curl` to `/ds-api/user-token`) — that path no longer exists for assistants.

**Why this is a hard gate.** The user usually does not know how their host authenticates an MCP
server, and the natural guess — typing credentials into the chat — is the one input this skill must
never accept. A bare *"you need to authenticate"* stalls the session on the single step the user
cannot work out alone; the table above is what gets them past it.
