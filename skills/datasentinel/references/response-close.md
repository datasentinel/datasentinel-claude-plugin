# Closing the response — composing the next-step menu

This file holds the **composition detail** for the next-step menu: which report options a menu carries
at each scope, how an inventory response differs, and how to read the per-analysis candidate lists.

**Read it before drafting the first next-step menu of the session.** The gate is in `SKILL.md` →
*Conversation rules → The closing-block invariant*. One read per session, not one per response.

**What is *not* here, and why.** The parts that must work even if this file is never read stay in
`SKILL.md`, because a session that omits the menu entirely is the failure that whole invariant exists
to prevent:

- The **invariant** itself — the menu is the last block, and it is send-blocking.
- **Which responses owe a menu** and the narrow exemptions.
- **What a complete menu contains** — 1–3 findings-driven options, the standing report options for the
  response's scope, a closing *Stop here*.
- The **clean-result rule** (nothing actionable still ships a menu) and the **five-question pre-send
  check**, whose item 4 carries the scope rule below in one line.

So the worst case if this file is unread is a menu with the wrong *report options*, not a missing menu.
`SKILL.md` remains authoritative: where the two appear to disagree, `SKILL.md` wins and the
disagreement is a bug here.

---

## The prove option — present whenever there is a finding to prove

Composition part 2 in `SKILL.md` puts a **prove a finding** line in every menu that follows a response
carrying findings. Three rules govern it, and the first is the one that gets broken:

- **One line, whatever the finding count.** *"Prove any of these findings — say which"*, and the user
  answers with a number. A menu that offers *"prove finding 1"*, *"prove finding 2"*, *"prove finding
  3"* has spent three of its lines on one capability and pushed the report options past the fold.
- **Dropped only when there is nothing to prove** — an inventory response (no findings), a bare error,
  or an all-clear whose only finding is *"nothing to report"*. A finding with no action still counts as
  a finding: *"the storage kept up"* is a claim, and a user is entitled to ask how you know.
- **It sits with the standing options, after the findings-driven ones**, and before the report options.
  It is not a findings-driven option — it doesn't propose an investigation, it proposes an audit of one
  already delivered.

Phrase it by what it does for the user, in the active profile's vocabulary — *"Show me why one of these
is true"* reads better to a developer than *"prove finding N"*. What happens when they pick it is
`references/analyses/prove.md`.

**On a proof response's own menu**, don't re-offer the finding just proved. Offer a *different* finding
only if the user appears to be auditing several; otherwise the menu returns to normal options.

## Which report options a menu carries — decided by the response's scope

> **Two standing options, and the second one has two formats.** The columns below read `PDF` and
> `HTML` because scope is what they decide, and scope is blind to format. The `HTML` column is really
> *the assistant-built report* — offered as **HTML** on a host that can hand over a file and as
> **Markdown** where it can't, one menu line either way. `SKILL.md` → *Interactive HTML report →
> Markdown report* owns that choice; nothing in this file changes it, and a menu never offers the two
> formats as two options.
>
> **The HTML row carries a short Markdown invitation** — a trailing clause on the same line
> (*"say 'as Markdown' if you'd rather paste it into a ticket"*), because the Markdown report is
> otherwise invisible to anyone who only reads the menu. It is a clause, not a row; it is dropped when
> the option is already Markdown; and it stays short, since it repeats every time. The rule and its
> reasoning are in `SKILL.md` → *The closing-block invariant*, composition part 3 — it is repeated here
> only because this is the file that composes the report options.

**The HTML option is unconditional; the PDF option is not.** A server-side PDF is always a report on **one instance**: `report <type>` requires an instance name before it will run (see *`$ARGUMENTS` handling*), so a menu that offers a PDF on a multi-instance result offers an action that can't execute until the user answers *"which one?"*. Decide from what the response in front of you is scoped to:

| The response is scoped to… | PDF | HTML | Which responses |
|---|---|---|---|
| **One resolved instance** — the user named it, or an earlier step chose it | **yes** | yes | workload, real-time, query, locks, tables, I/O, WAL, maintenance, replication, system, diag, config, single-instance annotations, and a two-window comparison (both windows are on the same instance) |
| **Many instances** — a ranking, a cohort, a sweep | **hidden** | yes | `references/analyses/fleet.md` in both its modes (fleet ranking and subsystem sweep), a fleet-wide annotations review, and any analysis run with an empty or non-`pg_instance` filter |
| **No instance yet** | **hidden** | hidden | an inventory response — see *Inventory responses* below |

**On a multi-instance result the drill-down is the path to the PDF, not a missing option.** A fleet menu's primary option is already *"drill into instance X"*, and the single-instance analysis it leads to carries the PDF option in its own menu — so the option is one step away, not lost. Don't compensate: no *"generate a PDF for the busiest one"* row alongside the ranking (that's the hidden option wearing a different label — the instance still isn't chosen), and no mention of the PDF in the prose instead.

**A user who asks for a PDF anyway still gets one.** This is a menu-composition rule, not a refusal. If the user asks for a PDF while the session is fleet-scoped, resolve the instance first — through *Choose an instance* in `SKILL.md`: `get_instances`, then match the name they give against the inventory (or narrow down to one if they don't know the name) and confirm it — then generate it, exactly as `report <type>` does. ❌ Never answer such a request with *"PDF reports aren't available for a fleet"*: they are, one instance at a time.

**Inventory responses — both options dropped.** `get_instances` ends up in two different kinds of turn, and only one of them owes a menu:

| The turn… | Owes a menu? | What closes it |
|---|---|---|
| **is the answer** — the user asked to see what's monitored (*"list the instances"*, *"show the agentless4 servers"*, *"what do we monitor in production?"*) and got a list back | **Yes** | the menu |
| **is a step** — `get_instances` ran to pick a target for an analysis, and the turn ends with the step-6 drill-down question or an instance proposal awaiting confirmation | No | the question |

A filtered request that matched **no instance** is neither row: it is *Choose an instance* step 8's *No match* case. The overview still ships — its count card states the miss (*"0 of N"*) and its axis panels show the whole fleet, which is the *"brief summary of what's available"* step 8 asks for — and the turn ends with the clarifying question (*which of these did you mean?*), not with a menu: there are no instances on screen to tie navigation options to.

**On a host-declared non-interactive run there is no menu at all**, on either row of that table. That is the seventh exemption in `SKILL.md` → *The closing-block invariant*, and this is where it bites most often: *"list my instances"* sent by a script is exactly the turn the first row covers, and a menu printed into a transcript nobody can answer is the failure the exemption exists to prevent. The navigation options below become declarative sentences naming what is worth looking at next; everything else about the response is unchanged.

When a menu is owed here, its composition is **3–4 navigation options plus a closing *Stop here*, with both standing report options dropped** — the only place in this skill where the HTML option goes too. The reason is mechanical, not stylistic: every `generate_*_report` tool needs an instance and a time window this turn hasn't established yet, and the assistant-built report — in either format — is built from analysis data that doesn't exist yet. Offering either one here produces an option the user can't act on without answering two more questions first.

The navigation options are tied to *this* inventory exactly as findings-driven options are tied to findings — name the instances, tags, or oddities actually on screen, never a generic *"analyse an instance"*:

> **What would you like to do next?**
> - **1** — Which of these four `agentless4` instances is busiest right now?
> - **2** — Analyse the current workload on one of them
> - **3** — Compare workload across all four
> - **4** — Look into why their WAL directories are larger than their databases
> - **5** — Stop here

**"Orientation" is not a gag rule.** *Choose an instance* step 3 calls the inventory overview *purely orientation*, and an inventory response carries no tuning advice. Neither of those suppresses the menu, and neither may be cited as a reason to omit it. The recommendation rules govern **advice to change state**; a menu proposes an **investigation**, which `references/communication-style-core.md` → *Recommendations — rationale, expected gain, impact order* explicitly excludes from what counts as a recommendation. An inventory response ends with a navigation menu **and** still offers no tuning advice — the two are not in tension.

**Reading the counts in `references/analyses/`.** Those files say *"offer next steps — 2–4 options"* and then list candidates. Treat each list as that analysis's **candidate menu**, not as a cap: take its findings-driven entries (1–3 of them, the ones tied to what you actually found), and add the standing report options this response's scope calls for — some files list them explicitly, some don't. **Never duplicate them** because a file already named them, and never treat a file's list of four as "full" and drop them. Where a single-instance analysis file says *"always keep both report options"*, that instruction is written for its own scope and is correct there; it never overrides *Which report options a menu carries* for a fleet or cohort result. The count in a per-analysis file describes its own candidates; the composition rule above is what the sent menu must satisfy.

