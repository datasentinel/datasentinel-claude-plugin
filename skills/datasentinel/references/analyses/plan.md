# Live execution plan

The plan the PostgreSQL planner would choose **right now** for one statement, obtained through a single live `EXPLAIN` on the instance — of a statement the user pastes into the chat, or, on PostgreSQL 16 and later, the *generic plan* of a statement the platform captured. Estimates only: nothing is executed, so there are no actual row counts and no timings. *"What plan does this get on crm-db: SELECT …"*, *"explain this statement on prod-eu-1"*, *"what would the planner choose now for that query?"*, *"did the new index change the plan?"*, *"run an EXPLAIN of this on the reporting database"*.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user **pastes a statement and asks for its plan** — *"what plan does this get on X?"*, *"explain this: SELECT …"*, *"EXPLAIN this delete on the billing database"*.
- The user asks **what the planner would choose now** for a query already under analysis — a drift check against the captured plan, or a check that a fix just applied (an index, refreshed statistics) flipped the plan.
- The **generic plan** option was picked from a `query.md` menu (its step 7 offers it on PostgreSQL 16+), or the **live plan of the pasted statement** option was picked from a `query.md` cold-start menu.
- Any `EXPLAIN` request aimed at a named instance.

Redirects — these are not this file:

- The **captured** plan — *"show me the plan of the slowest query"*, *"why is this query slow?"*, *"did the plan change between 14:00 and 15:00?"* — is `references/analyses/query.md`: the plan Datasentinel captured while the query ran, read against its stats and waits over a window.
- A pasted statement **with a profile question** attached (*"why is this slow?"* + SQL) is the `query.md` cold start; the live plan is at most one option in its menu.
- A workload-wide before/after is `references/analyses/compare.md`.

**Scope: live plans only.** When a captured plan is already in hand (arrival from a query analysis), it is shown as the baseline and read per `query.md`; this file never fetches one — it never calls `get_query_details`.

## Hard requirement — `real_time_access`

The one tool this analysis runs is **`get_current_execution_plan`**, a live snapshot tool that needs `real_time_access = true` (see *Live snapshots* under *Tool reference* in `SKILL.md`). It asks the instance for a plan; there is no stored equivalent.

- **`real_time_access = true`** → run the procedure below.
- **`real_time_access = false`** → a live plan is not available on this account. Say so in one line — no apology, no listing of what the tool would have done — and offer the captured-plan route: `query.md` over a confirmed window, whose `get_query_details` returns the plan(s) that actually ran. For pasted SQL that was never captured, that route needs the statement to have run on the instance; say that too.
- **Helper absent in the target database** → the call fails with an error naming `datasentinel_analytics`, the function that runs the `EXPLAIN`. Relay it in one line as *the helper is not installed in that database* — never as a planner, permission or syntax error — with the one advice line (`SKILL.md` → *Choose an instance*, step 10, *Agent version check* — the wording lives there, not here). For a PLAIN-profile user the relay is that step's *PLAIN, helper absent* line, with no procedure named. It is per database, so another database of the same instance may carry it: say so when the query's profile names several, but never switch `database` silently and never retry. Then offer the captured-plan route exactly as for `real_time_access = false` above.

**Second precondition — PostgreSQL 16 or later for anything generic.** Every call whose `query_text` starts with `(GENERIC_PLAN)` — a captured statement, or pasted SQL carrying bind markers — needs the instance's **major version ≥ 16**, read from the `version` field of its `get_instances` row (the same field that gates `get_postgresql_stat_io`; `"16.0"` qualifies, `"15.6"` and `"11.8"` do not). Check it **before the option is proposed**, not only before the call: a *generic plan* option offered on an instance below 16 is an option the user cannot take up.

**The reading gate applies.** The tool returns the same `{context: {sections, analysis_guide}, metrics}` envelope as every other tool — the plan text sits in `metrics` as `explain_plan.plan`, not as a JSON node tree — so `context.sections` and then `context.analysis_guide` are read before the plan is interpreted, as `SKILL.md` → *Interpreting analytics responses* requires for all five live tools; its guide wins over *How to read a live or generic plan* below where they differ. **The plan is built as the helper's owner, not as the application.** The `datasentinel_analytics` helper that runs the `EXPLAIN` is `SECURITY DEFINER`: the planner sees the function owner's `search_path`, row-level-security policies and per-role settings (`references/tools.md` → the `get_current_execution_plan` row). So an **unqualified** relation name in a paste may resolve to a different table than the application's, and a plan that differs from the captured one is first checked for that — propose a re-run with the names qualified, before reading a different scan as a planner change: the schema is resolved per *Single-table tools* in `references/tools.md` (asked as which schema the application uses only when nothing in hand resolves it), and the re-run happens only once the user agrees, because it changes the pasted text: *the plan may be reading `public.orders` rather than the application's `orders`; re-run it with `sales.orders`?*

## Building `query_text` — source, placeholders, version

`get_current_execution_plan` takes `pg_instance`, `database` and `query_text`, all required. **The tool prepends `EXPLAIN` itself**: `query_text` never starts with the verb, and the only option it may carry is the `(GENERIC_PLAN) ` prefix. What goes in it is decided by three things — where the SQL came from, whether it carries `$n` bind markers, and the instance's version:

| Source | Bind markers | Version | `query_text` | Proposable |
|---|---|---|---|---|
| SQL the user pasted | none found | any | the statement verbatim, bare — a type `EXPLAIN` accepts (see *Statement types*) | yes — as a *live plan* |
| SQL the user pasted | `$1`, `$2`, … found | 16+ | `(GENERIC_PLAN) ` + the statement verbatim, **after the user confirms** | yes — as a *generic plan* |
| SQL the user pasted | `$1`, `$2`, … found | 15 or below | no call — one sentence offering the literal-value paste (a type `EXPLAIN` accepts) | no |
| A statement the platform captured | by origin (see below) | 16+ | `(GENERIC_PLAN) ` + the normalised text verbatim, placeholders kept | yes — as a *generic plan*, from `query.md` step 7 |
| A statement the platform captured | by origin | 15 or below | no call — the one-sentence decline | no |

**Why platform text needs the generic plan.** Every query text the platform returns (`get_top_queries`, `get_query_details`) is `pg_stat_statements` **normalised** text: its literals are replaced by `$1`, `$2`, … and a plain `EXPLAIN` on it fails the moment one is present (*there is no parameter $1*). A field session hit that failure and asked to rerun with *"representative"* literals — which yields a plan for a statement that never ran and proves nothing about the one that did. **Never substitute values for the placeholders, on any version, and never ask permission to.** From PostgreSQL 16, `EXPLAIN (GENERIC_PLAN)` accepts the markers and returns the plan the planner picks *without knowing the values* — the generic plan a prepared statement **may** settle on: the plan cache switches to it only after five custom plans, and only when its estimated cost is not much higher than theirs, unless `plan_cache_mode` forces one choice (`force_generic_plan` / `force_custom_plan`), so the application's statement is not necessarily running this plan. The `plan_cache_mode` the platform collects is the **instance** value: a role, a database or the application's own session can override it, and no tool shows that override — so the collected value never settles which plan the application's sessions ran. That is the answer to the placeholder problem on 16+; the decline is the answer below. Two things about the markers themselves: the platform's `$n` numbering **continues after the statement's own bind parameters** — a statement sent with `$1` and `$2` whose literal `LIMIT 50` was normalised shows `LIMIT $3` — so the numbers in the captured text are not the application's; and on **PostgreSQL 18** the normalisation squashes a list of constants to a single marker with a comment (`IN ($1 /*, ... */)`), so the generic plan of such a text is planned for a **one-element** list, whatever length the application sent.

**A captured statement is generic by origin.** The platform's text gets the `(GENERIC_PLAN) ` prefix whether or not a marker is visible — a statement with no constants carries none, and the rule keys on where the text came from, never on a scan of it.

**The placeholder parse — pasted SQL only.** Before building `query_text` from a paste, scan it for bind markers. A marker is a `$` immediately followed by digits (`$1`, `$12`) that stands as **its own token**: the character before the `$` is not a letter, digit, underscore or `$` (so it is not the tail of an identifier), and the token is **not** inside a single-quoted string, a double-quoted identifier, a dollar-quoted body (`$$ … $$`, `$fn$ … $fn$`) or a comment. So `WHERE aid = $1` carries a marker; `'$1.00'` is a price, `"$1"` is a quoted column name, `column$1` is a valid unquoted identifier, `$body$ … $body$` is a function body and `-- see $1` is a comment — none is a marker, and a paste that carries only those runs bare. **The parse decides the option; the user decides the call.** Under-firing is the safe error: a plain `EXPLAIN` on a missed marker fails loudly with *there is no parameter $n*, which is reported in one line (no retry). The recovered marker then takes the same road as one the parse found — step 5's eligibility check first: on PostgreSQL 16+ with a supported statement type, the confirmation question below; below 16, the one-sentence offer of the literal-value paste; an unsupported type, its own decline. The confirmation is never the reflex answer to that error.

**The confirmation question — whenever the parse found markers.** A paste that carries markers cannot run bare, and the assistant does not switch to the generic option on its own reading. Ask one question and stop — a clarifying question, which owes no Key points and no menu:

> This statement carries `$1` and `$2` bind markers, so a plain `EXPLAIN` cannot run on it. On this instance (PostgreSQL 16) I can run a **generic plan** — the plan the planner would choose without knowing the values, estimates only. Shall I run it that way, or would you rather paste the statement with its literal values for a plan specific to them?

The next turn runs whichever the user chose. On PostgreSQL 15 or below the question is not asked — there is no generic option to confirm; see *the two outcomes below 16*.

**Pasted SQL, bare.** `query_text` is the user's statement **verbatim** — no `EXPLAIN` verb, no option, no reformatting, no "fixing" a typo or completing a fragment (a statement the user did not finish is asked about, not completed). Two edits are allowed, each proposed and run only once the user agrees, and each said in the source line above the fence: a cast on a bind marker (*Type ambiguity* below) and a table name qualified with its schema (*The plan is built as the helper's owner, not as the application* above). One statement per call: a paste holding several statements gets one call per statement, or a question about which one. **A wrapper the user typed is not part of the statement.** When the paste's first token **after any leading whitespace and comments** (`-- …` lines, `/* … */` blocks — a paste often opens with *`-- current plan`*) is `EXPLAIN` — bare, with a legacy keyword (`EXPLAIN ANALYZE`, `EXPLAIN VERBOSE`) or with an option list (`EXPLAIN (ANALYZE, BUFFERS)`) — strip the verb and its options before anything else, leaving the comments with the statement: the tool prepends `EXPLAIN`, so reproducing the wrapper would send `EXPLAIN EXPLAIN …` and fail. The *statement after the wrapper* is what the verbatim rule protects, what the marker parse runs on, and what goes in `query_text`. The options are dropped, never forwarded — one sentence says so when they included `ANALYZE`, because `ANALYZE` would execute the statement and the tool never does.

**The generic plan — what it is and its limits.** The plan for *any* value: selectivity and partition pruning are estimated without the literals, so it can legitimately differ from the custom plan that ran on the observed values. Three limits, stated when they bite:

- **Estimates only.** `(GENERIC_PLAN)` cannot be combined with `ANALYZE`, so the result never carries actual rows or timings. Verification with actuals is a later-window re-profile in `query.md`.
- **Statement types — two lists, read on the top-level statement** (after any leading comments and `WITH` clause — a CTE-prefixed `SELECT` is a `SELECT`). *Explainable*: what `EXPLAIN` itself accepts *through this tool* — `SELECT` (including its `TABLE relation` form: `TABLE orders` and `WITH … TABLE cte` are `SELECT`s, classified as such before the list is applied), `INSERT`, `UPDATE`, `DELETE`, `MERGE`, `VALUES`, `DECLARE`, `CREATE TABLE AS`, `CREATE MATERIALIZED VIEW AS` — with one version caveat: **`MERGE` exists only from PostgreSQL 15**, so on an instance running 14 or earlier (the inventory row's `version`) a `MERGE` is not explainable there, bare or otherwise, and the one sentence names that version — never the PostgreSQL 16 generic-plan sentence. **`EXECUTE name(…)` is deliberately absent**, although `EXPLAIN` accepts it: a prepared statement exists only in the session that prepared it — the application's — and the tool runs on its own connection, where the call fails with *prepared statement "name" does not exist*. Treat a pasted `EXECUTE` as not explainable: one sentence saying so, and ask for the underlying SQL the statement was prepared from. A `CALL`, a `DO`, any other DDL or utility statement is **not explainable and has no live plan in any form** — not bare, not generic, not with literal values: one sentence saying so, **no literal-value offer** (pasting `CALL process_order(1)` would only turn a decline into a failed call), then the menu. *Generic-plan capable*: the subset `PREPARE` accepts bind markers in — `SELECT` (a `TABLE …` form included), `INSERT`, `UPDATE`, `DELETE`, `MERGE`, `VALUES`. An explainable statement outside that subset (a `DECLARE … $1`, a `CREATE TABLE AS SELECT … $1`) that carries markers gets its own one-sentence decline — the generic plan is **documented for the statement types `PREPARE` accepts, and this skill does not attempt it on the others** (a policy, stated as such: *"not documented to work, so not attempted"*, never *"it fails"*, which has not been established) — with the literal-value paste offered for a paste, or the captured plan / later-window re-profile for a captured statement. Never the version sentence for either, which would be false on 16+. Both lists are checked in step 5, **before** any confirmation question: the user is never asked to approve a generic plan of a `CALL`.
- **Type ambiguity.** When a marker's type cannot be inferred, the call fails with *could not determine data type of parameter $n* (or a function / operator ambiguity error — *operator is not unique* or *function … is not unique*). The fix is a cast on that marker (`$1::integer`, the type read from the captured plan or from the column it is compared with). That is **not** a silent retry: report the error in one line, propose the cast, and run again only once the user confirms (*No automatic retries*, `SKILL.md`).

**The two outcomes below 16.** Each is one sentence, then the menu:

- **A captured statement** (generic-plan capable — step 5 has already declined the rest with their own sentence) has no live plan: a captured statement gets a live plan only through the generic-plan `EXPLAIN`, which needs PostgreSQL 16, and this instance runs an earlier version. Mention the `$n` failure only when the text actually carries markers. Offer the captured plan (`query.md`) or a later-window re-profile. Because the user asked directly, the sentence may add that a live `EXPLAIN` needs the statement pasted with its literal values — an answer, not a proposal.
- **Pasted SQL with markers** (of an explainable type — step 5 has already declined the rest): a generic plan needs PostgreSQL 16; paste the statement with its literal values and a plain `EXPLAIN` runs on any version. No *generic plan* option goes in the menu on this instance.

**`database` — required, resolved in this order, never guessed.** (1) The query's profile, when a `get_query_details` result from this session names the database; (2) the user's message, when it names one; (3) otherwise **ask**, offering the instance's `databases` list from `get_instances` as the choices. Never `postgres` by default, never the first entry, never inferred from a schema-qualified table name. The question is a clarifying question and owes no menu.

❌ **Forbidden**, whatever the wording of the request:

- `query_text` carrying `$n` markers without the `(GENERIC_PLAN) ` prefix — it fails; or carrying that prefix on an instance below 16, from any source;
- running `(GENERIC_PLAN)` on pasted SQL without the user's confirmation that the markers are bind markers and the generic plan is what they want;
- writing the `EXPLAIN` verb into `query_text`, or any option other than `(GENERIC_PLAN)` — `ANALYZE` would execute the statement;
- substituting literals, sample values or *"representative"* values for `$n` markers, or asking permission to;
- proposing a *generic plan* on an instance whose `version` was not read, or is below 16;
- adding a type cast, or changing anything else in the statement, and re-running without the user's confirmation;
- calling without a `database` from the profile or from the user, or with no statement — a bare `explain` gets a question, not a call;
- telling the user to run a plain `EXPLAIN` themselves on the captured text — it fails for them for the same reason (the one exception is the plan-advice procedure in `references/analyses/query.md`, whose `EXPLAIN (GENERIC_PLAN, …)` the user runs on PostgreSQL 19+);
- offering the literal-value paste, or running a bare `EXPLAIN`, for a statement type `EXPLAIN` does not accept — a `CALL` with values is still a `CALL`;
- forwarding an `EXPLAIN` wrapper the user typed, or any option inside it, into `query_text`;
- routing a pasted-SQL plan request through the `query.md` funnel — no `query_md5_id`, no time window, no `get_top_queries`, no `get_query_details` is needed to explain a paste.

## How to read a live or generic plan (read before interpreting)

- **Estimates, never actuals.** Every figure in the plan is the planner's guess; nothing ran. Phrase every conclusion as **shape** — *"the planner would now choose the index"*, *"the join would be a hash join"* — never as runtime (*"this will take 40 ms"*). The captured plan, when there is one, remains what actually ran.
- **Generic vs custom.** A generic plan is the choice for any value; the captured plan was the choice for the observed values. A difference between them is a **lead to explain** — an index added since the window, refreshed or stale statistics, or simply selectivity the planner cannot see without the literal — not a regression or a fix by itself.
- **Pasted literals give a custom plan for *those* values.** *"WHERE status = 'pending'"* is planned for `'pending'`; a different value may get a different plan. Say so when the user generalises.
- **Node signals** — sequential scans with a selective filter, nested loops on a large outer set, sorts the planner expects to spill — are read with the usual-suspects table in `references/analyses/query.md` → *How to read a query's profile and plan*. Only the estimate side of that table applies here.
- **`rows` is the output if the node ran to completion, not what it touches.** Under a `Limit`, a child's `rows=14582` is the planner's count for the *whole* predicate; the `Limit` stops the scan early, and its own cost (far below the child's total) shows how early the planner expects to stop. How many rows are actually *touched* — `Rows Removed by Filter`, loops — exists only on an `EXPLAIN ANALYZE`, which a live plan never carries. Say *"estimates N rows match; the Limit stops after the first M"*, never *"scans N rows to return M"*.
- **A parameterised `LIMIT` is a guess.** With `LIMIT $n` the planner cannot know the count and assumes **10 % of the input rows**: the `Limit` node's `rows` is that fraction of its child, not a typical page size. Because the guess decides between an early-stopping index scan and a full scan plus sort, a generic plan can differ from the custom one on this alone — name it as a candidate cause before reading a shape change as the effect of an index or of statistics.
- **A live plan can be planned under advice too (PostgreSQL 19+), but it never checks a pin.** The helper's session applies whatever stash its own `pg_stash_advice.stash_name` names — a database-level setting reaches it, a role-level one made for the application does not — and the `(GENERIC_PLAN)` form of a statement can have a different query ID from the form the application sends. So read a `Supplied Plan Advice:` section or `Disabled: true` nodes per `references/analyses/query.md` → *How to read a query's profile and plan*, and never use a live plan to confirm or refute a pin: the re-profile in that file's *Pinning a plan — PostgreSQL 19 plan advice* does that.
- **The `analysis_guide` of the tool wins.** The envelope ships one (see *Hard requirement*): where it and this section differ, the guide decides.

## Procedure

1. **Identify the instance** — the *Choose an instance* workflow in `SKILL.md` if it isn't already fixed. Keep the inventory row: its `version` decides whether a generic plan is possible, and its `databases` list is what a database question offers.
2. **Check `real_time_access`.** `false` → the one line and the captured-plan route from *Hard requirement*; stop. Nothing below is worth asking about when no call can run.
3. **Make sure there is a statement, then classify its source.** A bare `explain` — the command with no SQL after it, and no query analysis in this session to take a statement from — has nothing to plan: ask for one and stop — *paste the statement to explain, or name a query already analysed in this session* — a clarifying question that owes no menu and triggers no call. Never build `query_text` from nothing, and never fetch a statement to fill the gap. With a statement in hand: platform-held text comes from a `get_query_details` result already in this session (arrival from `query.md`). A query the user *names* with no analysis behind it goes through `query.md` first — this file never calls `get_query_details` to fetch a statement. Everything else is a paste.
4. **Parse a paste for bind markers**, as described above. A captured statement is generic by origin — no parse.
5. **Eligibility check — three verdicts in this order, for any source, none needing a question.** (a) **Explainable?** For a paste *and* for a captured statement asked about directly: the top-level statement (after leading comments and any `WITH`) must be one `EXPLAIN` accepts — the first list under *Statement types* — and a `MERGE` only on an instance running PostgreSQL 15 or later (below that, one sentence naming 15, no call). A `CALL`, a `DO` or another non-explainable statement has no live plan in any form, on any version → one sentence saying so, **no literal-value offer, never the version sentence**, then the menu; stop. (b) **Generic-plan capable?** Whenever the option will be `(GENERIC_PLAN)` — a captured statement, or a paste with markers: the top-level statement must be a `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `MERGE` or `VALUES` (a `WITH` is not a statement type: `WITH input AS (SELECT $1::int AS id) SELECT * FROM input` is a `SELECT`). Otherwise → the statement-type decline from *The generic plan — what it is and its limits* (the policy sentence: not documented to work, so not attempted) — the literal-value paste offered for a paste (it is explainable, so a bare `EXPLAIN` of the literal version runs), the captured plan or a later-window re-profile for a captured statement — then the menu; stop. Read before the version so that a statement this skill would not plan generically on any version is never told it needs PostgreSQL 16. (c) **Version.** Still on the generic path: major version below 16 (the inventory row from step 1) → the matching one-sentence outcome from *the two outcomes below 16*, then the menu; stop. A confirmation is never asked for an operation that cannot run.
6. **Confirm with the user when the parse decided the option** — a paste with markers that passed step 5 gets the confirmation question and the turn ends there. A bare paste needs no confirmation; a captured statement the user just picked from a menu (or asked about by name) needs none either — the request *was* the confirmation. When the database is also unknown at this point, ask for it **in the same message** as the confirmation, so an eligible request costs one extra turn, not two.
7. **Resolve the database** per the resolution order in *Building `query_text`* — profile, then the user's message, then ask. It is needed only for a call that will actually run, which is why the access, statement and version gates come first: a request that cannot run never draws a database question.
8. **Build `query_text` exactly per the table and call once.** Pre-call display as everywhere (`SKILL.md` → *Pre-call display*); no time window. Read the response's `context.sections` and `context.analysis_guide` before its plan (*Hard requirement* — the reading gate applies). On an error: report it in one line, no retry. A type-ambiguity error on the generic path → propose the cast (step 6's confirmation rule applies to the re-run). Never repair a paste.
9. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**, prose on the next line.

   ```markdown
   ## Live plan — <instance>, <database>, as of <HH:MM> local
   (`## Generic plan — …` when the call carried the prefix)

   ### Key points
   2–4 headlines — label, value, qualifier: the source (pasted / generic), the top node, the estimated rows and cost at the root, the one signal that matters. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only, and only when the plan carries a signal
   One `#### <N> — <headline>` sub-block per finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote. A plan with nothing to fix has no findings block — say the plan is sound in the reading instead. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### The statement
   The SQL in a ```sql code block, verbatim — the pasted statement (after any `EXPLAIN` wrapper the user typed was removed, per *Pasted SQL, bare*), or the normalised text as returned with its placeholders. One line above it naming the source — and, when a wrapper was removed or a cast or schema qualification the user confirmed was applied, saying so, since the block is the statement and not the paste.

   ### Execution plan
   The plan text in a plain ``` code block, labelled *live plan* or *generic plan*. When a captured plan is in hand, its fence comes **first**, labelled *captured plan*, then the live one — a comparison that shows one of the two proves nothing. Then the reading: the top node, the scan and join choices, the one or two signals that matter — as shape, never as runtime (*How to read*, above).
   ```

   **There is no `### Underlying objects` section here, on purpose.** The object-health step that every `query.md` analysis carries needs a window or a parent analysis; in a plan-only response it is a menu option, not a section.

   **Profile rendering.** The scaffold above is the TECHNICAL layout. How each profile renders it — and the errors on both sides — is in `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*.

   **PLAIN profile — the scaffold collapses into numbered findings sections**, exactly as `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* prescribes; the shape is not restated here. Specific to this file: **both code fences survive the collapse** — the statement and the plan text still render, each followed by **one line of plain-language gloss** naming what to look at; showing them is not a TECHNICAL-profile privilege. The jargon table is the one in `references/analyses/query.md` step 6 (*execution plan* → *"the step-by-step strategy the database uses to answer the query"*, and so on), plus one term of this file's own: *generic plan* → *"what the database would plan without knowing the actual values"*. A plan with no finding renders as the two fences, their gloss lines, and a one-line verdict.

   **Menu candidates** (1–3 findings-driven options, a prove option when there are findings, both standing report options, Stop — composition per `SKILL.md` → *The closing-block invariant* and `references/response-close.md`):
   - Locate the statement in a confirmed window for its stats, waits and captured plan — `query.md` from step 2 (pasted SQL that was never profiled).
   - Check the health of the relations the plan touches — `query.md` step 4's route, or the live check in `tables.md`.
   - Re-run the same live plan after a fix the user is about to apply — on request; the assistant does not schedule it.
   - Re-profile over a later window (`query.md`) — the only verification that carries actual rows and timings.
   - The **assistant-built report** — its *Query detail* tab holds the statement and the plan(s), captioned by provenance (`assets/README.md`).
   - The **platform PDF**: `generate_query_report` when a `query_md5_id` exists (arrival from a query analysis); otherwise a **period** report, which asks its window when picked — a pasted statement has no id.
   - Stop here.

   **The decline replies.** The two one-sentence outcomes below 16 and the `real_time_access = false` line are each **one sentence plus the menu** — and none of them is preceded by a database question, since the gates that produce them come before step 7 — the menu's findings-driven options are the offers the sentence makes (captured plan, later-window re-profile, or the literal-value paste), with the standing options and Stop as always. **No Key points block on a decline** — nothing was measured — a flagged deviation from *Default behaviour* in `SKILL.md`, on the same footing as a clarifying question. The confirmation question of step 7 is a clarifying question and carries neither Key points nor a menu.

## Charts

**No chart is required.** A plan is a tree of estimates, not a metric family; the *Key points* block is the mandated visual, and the **plan text in its code fence is the body** — a documented deviation from the every-analytics-result-gets-a-chart default in `SKILL.md` → *Default behaviour*, **flagged here as an exception under the precedence rule**, on the same footing as the annotations event list and the prove analysis. What changes vs. other analyses:

- **Key points is not exempt** — it still opens the response in every environment: cards through `show_widget` with charts on, the two-column Markdown table with charts off.
- **The body visualization is the plan fence**, at both rungs. Optionally, a node table **alongside** it — never instead of it (`SKILL.md` → *Code blocks are rung-independent too*): at most five columns, `Node` · `Est. rows` · `Est. cost` · `Note`, one table per plan, and for a captured-vs-generic comparison a four-column `Node · Captured · Generic · Read` table below both fences.
- No `show_widget` chart call, and no *Key observations* fallback table pretending to be one.

## Full response stack — worked example (TECHNICAL, charts on)

The user pasted a statement with its literal values and asked for its plan on `pg-crm-3330@:9342` (PostgreSQL 16.0); the database question was answered *crm* in the previous turn. The parse found no bind markers, so the statement runs bare — no confirmation step, no version constraint.

````
1. ## Live plan — pg-crm-3330@:9342, crm, as of 10:42 local

2. show_widget call — Key points metric cards (single call, 3 cards):
     "Source — pasted statement — live plan, estimates only"
     "Top node — Index Scan Backward on customers — via created_at index"
     "Estimated — 14,582 rows match the date, Limit stops at 100 — country filtered row by row"
   ↑ Block 2. First widget call. MUST come before anything else. Metric cards, not a chart.

   (No chart for this analysis — the plan text below is the body visualization.)

3. ### Key findings
   #### 1 — The country filter runs after the index, not inside it
   | Evidence | Action |
   > ### Expected gain
   ↑ One #### sub-block per headline finding, most impactful first — heading,
     two-column table, gain blockquote. Only when the plan carries a signal.

4. ### The statement
   As pasted, with its literal values.

   ```sql
   SELECT c.id, c.email
     FROM customers c
    WHERE c.country = 'FR'
      AND c.created_at >= '2026-09-01'
    ORDER BY c.created_at DESC
    LIMIT 100
   ```

5. ### Execution plan
   Live plan — the planner's choice now, estimates only.

   ```
   Limit  (cost=0.43..812.19 rows=100 width=40)
     ->  Index Scan Backward using customers_created_at_idx on customers c  (cost=0.43..118402.55 rows=14582 width=40)
           Index Cond: (created_at >= '2026-09-01 00:00:00'::timestamp without time zone)
           Filter: ((country)::text = 'FR'::text)
   ```
   ↑ The plan text verbatim, in a plain fence, labelled. No `actual` figures exist
     on a live plan — none may appear here.

   The planner walks the created_at index backwards and drops non-FR rows one at a
   time until 100 survive. The inner node's 14,582 is its estimate for every row
   since 1 September if the scan ran to completion; the Limit's cost (812 against
   the scan's 118,402) shows it expects to stop well before that. How many rows it
   actually reads before 100 French ones survive is not in a live plan — only an
   EXPLAIN ANALYZE carries it. An index on (country, created_at) would let it stop
   after the first 100 matching rows. Shape only — nothing ran.

6. **What would you like to do next?**
   1 — Profile this statement over a window (stats, waits, captured plan)
   2 — Check the health of customers and its indexes
   3 — Prove finding 1
   4 — Generate a PDF report for a period (Datasentinel platform)
   5 — Generate an interactive HTML report
   6 — Stop here
````

For PLAIN profile, replace step 3 onward with the numbered findings sections per `references/communication-style-core.md` → *Rendering an analysis scaffold per profile*, jargon translated. The Key points cards (block 2) and the closing menu are unchanged in shape. **The two code fences survive the collapse**, each followed by its one-line gloss (*"the second line is the database reading customers newest-first through an index and discarding every non-French row it meets"*).

## Full response stack — charts off

The generic path: a query analysis on `pg-crm-3330@:9342` (PostgreSQL 16.0) has just run over 14:00–15:00, the user added an index on `orders (status, created_at)` and picked *generic plan check* from the menu. The statement, its database (*crm*) and the captured plan come from that analysis's `get_query_details` result; `query_text` is `(GENERIC_PLAN) ` followed by the normalised statement, placeholders kept.

````
1. ## Generic plan — pg-crm-3330@:9342, crm, as of 15:20 local

2. ### Key points
   | Metric          | Value                                                   |
   |-----------------|---------------------------------------------------------|
   | Source          | captured statement — generic plan, estimates only       |
   | Top node        | Index Scan on orders — via the new (status, created_at) index |
   | Change          | Seq Scan in the window → Index Scan now                 |
   | Still to verify | actual timings — a later-window re-profile              |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–4 rows.

3. ### Key findings
   #### 1 — The new index flips the plan's shape
   | Evidence | Action |
   > ### Expected gain
   ↑ Same shape as with charts on.

4. ### The statement
   As captured by the platform — placeholders are the platform's.

   ```sql
   SELECT o.id, o.customer_id, o.total_amount
     FROM orders o
    WHERE o.status = $1
      AND o.created_at >= $2
    ORDER BY o.created_at DESC
    LIMIT $3
   ```

5. ### Execution plan
   Captured plan — what ran during 14:00–15:00.

   ```
   Limit  (cost=48213.77..48213.80 rows=1 width=52) (actual rows=50 loops=1)
     ->  Sort  (cost=48213.77..48213.80 rows=1 width=52) (actual rows=50 loops=1)
           Sort Key: o.created_at DESC
           Sort Method: top-N heapsort  Memory: 41kB
           ->  Seq Scan on orders o  (cost=0.00..48213.76 rows=1 width=52) (actual rows=90142 loops=1)
                 Filter: (((status)::text = 'pending'::text) AND (created_at >= '2026-09-14 00:00:00'::timestamp without time zone))
                 Rows Removed by Filter: 3812004
   ```

   Generic plan — the planner's choice now, for any value, estimates only.

   ```
   Limit  (cost=0.56..3872.74 rows=903 width=52)
     ->  Index Scan Backward using orders_status_created_at_idx on orders o  (cost=0.56..38712.40 rows=9031 width=52)
           Index Cond: (((status)::text = $1) AND (created_at >= $2))
   ```
   ↑ Two fences, captured first. Only the captured fence carries `actual` figures;
     the generic one cannot. The Limit's rows=903 is the 10 % guess for `LIMIT $3`
     (a tenth of the scan's 9,031), not the 50 the captured call ran with.

   | Node        | Captured                     | Generic                          | Read                          |
   |-------------|------------------------------|----------------------------------|-------------------------------|
   | Scan        | Seq Scan, 3.8 M rows removed | Index Scan, both predicates in the index | the index is used     |
   | Sort        | top-N heapsort               | none — index order serves the ORDER BY | one step fewer          |
   | Row estimate| 1 (actual 90,142)            | 9,031                            | closer, still an estimate     |
   | Limit       | 50 rows (the literal)        | 903 rows — 10 % guess for `$3`   | a generic-plan artefact       |
   ↑ Optional comparison table, alongside the fences, never instead of them.

   The planner now takes the new index for both predicates and reads it in
   created_at order, so the sort disappears. That is a change of shape, not a
   measured gain: the generic plan is planned for any value — its Limit assumes a
   tenth of the rows because `$3` is unknown, and that guess alone can tilt a plan
   toward an early-stopping index scan — and the captured one ran on 'pending'
   with LIMIT 50; a later-window re-profile is what confirms the timing.

6. **What would you like to do next?**
   1 — Re-profile this query over a later window to confirm with actual timings
   2 — Check the health of orders and its indexes now
   3 — Prove finding 1
   4 — Generate a PDF report for this query (Datasentinel platform)
   5 — Generate an interactive HTML report
   6 — Stop here
````

For PLAIN profile, the same collapse as above: numbered findings sections replace step 3, the two fences stay with one gloss line each (*"the first plan read the whole orders table; the second uses the new index and reads only the matching rows — what the database would plan without knowing the actual values"*), and blocks 1–2 and the menu keep their shape.

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*). The plan fences are the body visualization (they take the chart slot) and never sit above it.

**The two short replies, for contrast.** Neither carries Key points; the confirmation question carries no menu either, the decline does.

- A paste carrying `$1` and `$2` on PostgreSQL 16 gets the confirmation question from *Building `query_text`* and nothing else; on *generic*, the next turn runs `(GENERIC_PLAN) ` + the paste and renders the stack above with `## Generic plan — …` as its header and *pasted statement — generic plan* as its source.
- The same paste on PostgreSQL 15 gets one sentence — *a generic plan needs PostgreSQL 16; paste the statement with its literal values and I can run a plain EXPLAIN on it* — followed by the menu, with no *generic plan* option in it.
