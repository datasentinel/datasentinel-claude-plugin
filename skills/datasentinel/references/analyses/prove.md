# Proving a key finding

Justification of a single finding the assistant has already stated — *"prove finding 2"*, *"how do you know the accounts update is the write amplifier?"*, *"show me the evidence for that"*, *"why do you think autovacuum is behind?"*, *"are you sure?"*. The user is not asking for more analysis; they are asking whether the claim they were given **holds**, and on what.

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

## When to use this

- The user asks to **prove, justify, substantiate, or challenge** a finding: *"prove it"*, *"show me the evidence"*, *"how did you conclude that?"*, *"are you sure about finding 1?"*, *"convince me"*.
- The user picks the **prove option** from a next-step menu.
- The user disputes a finding outright — *"that can't be right"*, *"we changed that last week"*. A dispute is a proof request with a counter-claim attached; run this file and treat their objection as one of the alternatives to test.

Route away when:

- **The user wants more depth on the subject, not on the reasoning** — *"tell me more about that query"* is `query.md`, not this. The tell is whether they are asking about the **database** or about the **claim**.
- **The finding was a recommendation, not an observation** — *"why would raising `fillfactor` help?"* asks for a mechanism, which the `Action` cell and gain block already owe. Answer it there; don't build a proof scaffold around a lever.
- **Nothing has been claimed yet.** Without a prior finding there is nothing to prove — run the analysis the user actually wants.

### What "proof" means here, and what it does not

This is not a stronger restatement of the finding. A proof that only repeats the claim with more emphasis is the failure this file exists to prevent. Four things make it a proof:

1. **The evidence is named and traceable** — which value, from which tool, over which window.
2. **The inference is shown** — how those numbers get you to that claim, in steps a DBA could disagree with.
3. **The alternatives are tested** — what else would produce this evidence, and why each is ruled out or left open. This is the part that carries the weight.
4. **The bound is stated** — what the evidence does *not* establish, including where a stronger claim would need data the platform doesn't expose.

**And the verdict may be that the finding does not hold.** A proof is not an exercise in defending what was already said. If the evidence turns out thinner than the original wording implied, say so plainly, correct the claim, and rank the correction as the finding. *"I overstated that — here is what the data actually supports"* is a successful outcome of this analysis, not a failure of it. The user asked because they wanted to know; answering defensively wastes the one turn where the skill can catch its own error.

## The funnel

Deliberately short — most of the work is reasoning over evidence that already exists.

1. **Locate the claim.** Identify the finding by its number or by what the user quoted. Restate it in one sentence before doing anything else; if the restatement is ambiguous, ask which finding rather than proving the wrong one.
2. **Recover the evidence.** Prefer the data already in the session — the tool responses that produced the finding. Re-fetch only when that data is no longer in hand, and then **on the same instance and the same window** as the original analysis; the window is already confirmed, so don't re-ask it (this is not an exception to the time-window rule — the window is inherited, not invented).
3. **Fetch what the original analysis skipped**, if the claim needs it. A proof is allowed to call tools the parent analysis didn't — that is often precisely why the claim was under-evidenced. Same window, reading gate per call, parallel where independent.
4. **Test the alternatives.** For each competing explanation, state what evidence would distinguish it and whether you have that evidence.

## How to build a proof (read before drafting)

- **Only evidence that exists.** Every number in a proof comes from a tool response in this session. **Never reconstruct a figure from memory, never estimate one to fill a gap, and never restate a value the original analysis reported unless you can still see it.** If the finding rested on something you can no longer show, that discovery *is* the answer: the claim was unsupported, and saying so is the proof's result.
- **Name the source, paraphrased.** The evidence table says where each value came from — but the source-name and identifier suppression rules in `references/communication-style-core.md` apply in full. Say *"the per-statement execution statistics"*, not `pg_stat_statements`; keep object names, drop md5s and PIDs. A proof is not a licence to dump internals.
- **One step per line of reasoning.** The inference is where a DBA will disagree, so make each step separately attackable rather than fusing three into one sentence. *"WAL per row changed is 8 KB"* → *"the rows are ~100 bytes"* → *"so the volume isn't row data"* is three claims; write three.
- **Alternatives are mandatory, and "none" is not an answer.** Every finding has at least one competing explanation, even if it is *"this is normal for a table this busy"*. Where an alternative can be ruled out, say what ruled it out. Where it cannot, **leave it open and say so** — an alternative that survives is not a defeat, it is the honest bound.
- **Name the evidence class, and let it bound the wording.** Every value a proof cites is one of five kinds, and each kind licenses a different sentence: a **counter delta** over the window (`wal_bytes`, `calls`, `n_tup_upd` — a measurement of the whole window: *"generated 63 GB"*); a **sampled share** (wait-event and session-load figures from `get_workload` / `get_query_details` / `get_workload_summary` — *"most of its samples were in the log-write path"*, never *"its time was spent"*); a **point-in-time snapshot** (live sessions, progress fields, the `file_systems` section, one sample of a replication lag or replay backlog — true at one instant, *"at 14:37"*; the replication sample is the last one in the window and carries no time of its own, so it is cited as *the last sample in the window*, never at a clock time (`references/tools.md` → the `get_replication_metrics` row of *Per-tool reference*)); a **per-cycle average or its percentiles** (`min_time` / `max_time`, `perc_95`, `load_aas_percentiles`, `outgoing_percentiles` — never the extreme of a single execution, `references/tools.md` → *Fields that are not what their name suggests*); or an **estimate** (`n_live_tup`, `n_dead_tup`, the helper's `bloat_size`, anything derived from them such as `size ÷ n_live_tup` — planner-grade, re-based by each VACUUM or ANALYZE, *"roughly"*). Say which class each evidence row is, and write the inference in the words that class allows — an estimate cannot *rule out* anything, and a sampled share cannot *measure* a duration. A replication lag or replay figure of 0, whether one sample or a percentile, is also what the platform stores when there was nothing to measure, so on its own it cannot establish *caught up* (`references/tools.md` → the `get_replication_metrics` row of *Per-tool reference*, and *Fields that are not what their name suggests*).
- **The bound is part of the answer, not a disclaimer.** Distinguish three levels and use the wording that matches: **established** by the data in hand; **consistent with** the data but not established (a competing explanation survives); **not determinable** from what the platform exposes. The third is common and legitimate — of the holders of the vacuum cleanup horizon only an open session is visible: a prepared transaction, a standby's feedback (`hot_standby_feedback = on`, a parameter that is **not collected**, so whether it is on must be asked) and a replication slot's `xmin` are exposed by no tool (`references/analyses/maintenance.md` → the holder table under *How to read maintenance progress*), so a claim that depends on them is bounded by that, and the proof says which check an operator would have to run.
- **Confidence follows the alternatives, not the tone.** Don't grade a finding "high confidence" because it was stated confidently. If two explanations both survive, the verdict is *holds with caveats* at best, whatever the original wording was.
- **The per-tool `analysis_guide` wins** over the heuristics above when they conflict — `SKILL.md` → *Interpreting analytics responses* — the reading gate applies to every call this analysis makes.

### Profile gates still apply — a proof is where they leak

**A proof is the strongest pressure in the skill to over-share, because the honest instinct is to show everything.** Both restrictions hold at full strength:

- **PLAIN + the four infrastructure tools.** When the finding derives from `get_system_metrics`, `get_postgresql_metrics`, `get_postgresql_stat_io`, or `get_replication_metrics`, the proof is built **without their numbers** — see *Infrastructure metrics — PLAIN-profile restriction* in `SKILL.md`, Gate 3. What a PLAIN-profile user gets is the reasoning and the comparison at verdict level: *"the server's processor and memory were comfortable throughout the window, so the slowness is in the query path, not in compute — that comparison is what rules out the processor, though not the storage, which the monitoring does not time"*. The evidence table names what was compared and what it showed as a verdict, never the measurement. **"But they asked me to prove it" is not an exemption**, and it is the single most likely way this file gets a rule wrong.
- **Identifier and source-name suppression**, both profiles, every cell.

If a proof genuinely cannot be made without a restricted number, say what was compared and offer the finding as a verdict the user can escalate — the escalation carve-out in `references/communication-style-core.md` — rather than quoting the figure.

## Procedure

1. **Identify the finding.** By number (*"prove 2"*) or by quotation. If more than one finding matches, ask which — a wrong-target proof wastes the turn and reads as evasion.

2. **Restate the claim in one sentence**, in the active profile's vocabulary, and make it *precise*. Vague restatements can't be proved or refuted: *"the accounts update is the write amplifier"* becomes *"that one statement generated more WAL than every other statement in the window combined"*.

3. **Assemble the evidence from data in hand.** No tool call if the responses are still available. Note what supports the claim and, separately, what the claim asserted beyond them — that gap is usually the whole answer.

4. **Fill the gaps, if any.** Call what's needed on the same instance and window, batched where independent, reading gate per response. If the gap can't be filled from any tool, that becomes a *not determinable* bound rather than a reason to stop.

5. **Test each alternative explicitly.** Write the list before drafting: for the claim at hand, what else produces this evidence? Mark each **ruled out** (with what ruled it out), or **open** (with what would settle it).

6. **Set the verdict** from the alternatives, not from the original wording: **holds** (nothing else explains it), **holds with caveats** (an alternative survives but is less likely, and you say why), or **does not hold** (the evidence doesn't support the claim as stated — then correct it).

7. **Synthesise** using the template below.

8. **Offer next steps.** The list below is this analysis's **candidate menu, not a count** — take **at most three** of them, the ones tied to what the proof actually showed, and let `SKILL.md` → *What a complete menu contains* set the sent menu's shape (1–3 findings-driven, then the standing options per `references/response-close.md`). Candidates: fill the gap that left an alternative open (naming the tool's purpose, not its name), the live check an operator would need where the bound is *not determinable*, act on the finding now that it holds, or re-examine a neighbouring finding the proof cast doubt on. **Don't re-offer "prove this finding"** for the finding just proved — offer it for a *different* one only if the user seems to be auditing several.

## The output template

**All five sections are required, including on a refutation.** *What else could explain it* is never dropped: step 6 derives the verdict *from* the alternatives, so omitting the section hides the reasoning that produced it — and when a claim fails **because** something else explains the evidence, that something else is the most valuable thing in the response. On a *does not hold*, focus the section on the explanation that displaced the claim rather than surveying every candidate.

```markdown
## Proof — finding <N>: <precise restatement>, <instance>, <window>

### Key points
2–4 headlines: the verdict, its strength, **the decisive signal**, and the bound. The decisive signal is whatever actually carries the claim — often a number, but a session state, an event sequence, a lock mode, or the *absence* of an expected signal does the job just as well. **Never insert a magnitude because the slot looks like it wants one**: a qualitative finding proved with an irrelevant number is worse than one proved with the state that settles it, and inventing a figure to fill it is forbidden outright (*Only evidence that exists*).

### The claim
One sentence, precise, in the profile's vocabulary. What exactly is being asserted.

### The evidence
What was measured, its value, and which analysis it came from. Table.

### Why it follows
The inference, one step per line.

### What else could explain it
Each competing explanation, and whether it is ruled out or still open.

### Verdict
Holds / holds with caveats / does not hold — and what the evidence does not establish.
```

**TECHNICAL** renders *The evidence* and *What else could explain it* as tables per *Always prefer Markdown tables over prose* in `references/communication-style-core.md`; *Why it follows* is the numbered inference, one step per line. **PLAIN** keeps the same five sections with plain-language bodies — no internal names, no raw field names, application impact framing — and states the verdict in terms of what it means for the application. Neither profile uses its findings shape here: `#### <N> — <headline>` sub-blocks and `Why it matters` / `What to do` bodies are for *findings*, and this response has one claim, not a list.

**A correction outranks everything.** When the verdict is *does not hold*, the corrected claim goes in *Key points* and in *Verdict*, and the response says which earlier finding it replaces. Don't bury it under the evidence that refuted it.

## Charts

**No chart is required.** This analysis reasons over evidence rather than surveying it, and the *Key points* block satisfies the mandated visual — a documented deviation from the every-analytics-result-gets-a-chart default in `SKILL.md`, on the same footing as the annotations event list.

Two cases where one earns its place, capped at one:

- The proof **re-fetched** data the parent analysis didn't have, and the new series is what carries the inference (a trend across samples, a distribution).
- The claim is **comparative** and the comparison is the proof (this statement against the others, this window against a baseline).

Never re-render a chart the parent analysis already showed. Rung rules, palettes and caps are unchanged — see `references/visualization.md`.

## Full response stack — worked example (TECHNICAL, charts on)

```
1. ## Proof — finding 1: `UPDATE pgbench_accounts` is the window's dominant WAL producer
      — prod-db-01, 14:00–15:00 local

2. show_widget call — Key points metric cards (single call, 4 cards):
     "Verdict — Does not hold as stated — corrected claim below does"
     "What does hold — dominant WAL producer — 6.6× the next nineteen combined"
     "Row content — one integer column updated — rules out wide-row logical WAL"
     "Not established — the unranked tail — 20-row limit, platform filter, no instance total read"

3. ### The claim
   As originally stated: one statement generated 62.96 GB of write-ahead log in the hour
   — more than every other statement in the window put together.

   The second half of that goes beyond the evidence, and this proof narrows it. See Verdict.

4. ### The evidence
   | What was measured | Value | Where it came from |
   |---|---|---|
   | WAL generated by this statement | 62.96 GB | Per-statement execution stats, ranked by WAL |
   | WAL generated by the other ranked statements | 9.5 GB combined | Same ranking, rows 2–20 — **the ranking returns 20 rows by default**, so this is not every statement |
   | Rows this statement changed | 41.2 M | Same result (a counter over the window) |
   | What the statement changes per row | One integer column (`abalance`), filtered on the primary key | The statement text in the same result |
   | Average row width on the target table | ~100 bytes, **an estimate** | Table survey — size ÷ live-row estimate, so it includes dead space and is planner-grade |

5. ### Why it follows
   1. The WAL figure is per-statement and attributed by the platform — it is not a share I derived.
   2. 62.96 GB against 9.5 GB for the rest is a 6.6× gap, far larger than anything the aggregation across users and instances behind the ranking could produce (that aggregation corrupts the row's instance and query-id labels, not its WAL counter — see the per-statement rows of *Fields that are not what their name suggests* in the tools reference).
   3. At 41.2 M rows changed, that is ~1.5 KB of log per row.
   4. The statement updates a single integer column on a table whose rows the survey estimates at ~100 bytes: the change described is a few bytes, so the log records are two orders of magnitude larger than the data they describe — the volume is not the row content.

6. ### What else could explain it
   | Alternative | Status |
   |---|---|
   | Wide or TOASTed rows making the volume legitimate | **Ruled out by the statement text** — one integer column changes per row, and an integer is never TOASTed; the ~100-byte width is only corroboration, being an estimate that cannot rule anything out on its own |
   | Another *single* statement generating more but ranked lower | **Ruled out** — the ranking is by WAL, so a larger one would have surfaced above it |
   | The **unranked tail** collectively exceeding it — the ranking returned 20 rows | **Open** — no statement below rank 20 was returned, so their sum is unknown. This is what narrows the claim |
   | WAL that **no ranked statement can own** — statements the platform never recorded (fewer than 2 calls and under 1 s in a cycle, or new ones past the daily limit), statements nested inside functions (only top-level ones are tracked by default), entries evicted from the statement store, and WAL written by autovacuum, hint-bit setting and checkpoints | **Open** — none of it appears in a per-statement ranking, so even an instance-wide WAL total minus the top 20 would not be "the other statements" |
   | The window catching an atypical batch | **Open** — one hour only; a second window would settle it |

7. ### Verdict
   **Does not hold as stated.** *"More than every other statement combined"* was never
   measured: the ranking returned 20 rows, so the statements below rank 20 were never
   returned and their sum is unknown. Raising the limit would narrow the gap; it cannot
   close it, because the platform records a statement only once it reaches two calls or
   a second of total time in a cycle, and WAL from autovacuum, hint bits and checkpoints
   belongs to no statement at all — so an instance-wide total minus the ranked rows is
   not "every other statement" either.

   **Corrected claim, which does hold:** the statement is the window's dominant WAL
   producer by a wide margin — 6.6× the next nineteen combined — and its volume is
   amplification rather than row data. Both of those are established, and the finding's
   substance is unchanged: this is still the statement to act on.

   Also not established: *which* amplification. Full-page images and index maintenance
   both fit; the WAL analysis separates them with the table's HOT ratio and page count
   against the checkpoint interval (*The discriminator — WAL bytes per row changed* in
   that analysis) — see finding 1's action.

8. **What would you like to do next?**   ← Block 5. Always last.
```

**Charts-on note.** No chart beyond the Key points cards: every number here was already in hand, so neither of the two earning cases applies.

**Why this example ends in a refutation rather than a clean "holds".** It is the shape this analysis produces most often, and the one worth copying: the finding's *substance* survived and its *wording* did not — and the verdict follows the **wording**, because that is what was claimed. There is no fourth verdict for "mostly right": a superlative that wasn't measured *does not hold*, and the corrected claim goes underneath it. Softening that to "holds, narrowed" is the same overclaim in a politer register. Note where the narrowing came from — the alternatives table, which is why that section is mandatory. A proof that skipped it would have marked the original claim proved, on a ranking that never returned the statements it claimed to have beaten. **Check what your evidence set excludes** (a ranking's `limit`, a window's edges, a cohort filter) before ranking a superlative as established.

## Full response stack — charts off

```
1. ## Proof — finding 1: … (same header)

2. ### Key points          ← two-column Markdown table, 4 rows, same content as the cards above

3. ### The claim
4. ### The evidence        ← same table
5. ### Why it follows      ← same numbered inference
6. ### What else could explain it   ← same table
7. ### Verdict

8. **What would you like to do next?**
```

Identical apart from the Key points rendering — this analysis has no charts to lose, so the two rungs differ only in block 2. See *Chart fallback* in `references/visualization.md`.

## Full response stack — worked example (PLAIN, charts off)

Same five sections, no internal names, and the verdict framed as application impact. Three things to copy from it. The **server's own resources** row shows the profile gate working: the finding rested partly on server-side metrics, so the proof reports what the comparison *showed*, never the measurements. The **verdict is "holds with caveats", not "holds"**, because of what that comparison *cannot* show: the decisive signal is time spent getting transaction logs onto disk, and processor and memory headroom say nothing about how fast the storage acknowledges those writes — the monitoring has only a combined-device latency figure, which cannot isolate the log disk, and it was not read for this proof, so a slow log disk survives as an alternative and the proof says so instead of letting *"the server was comfortable"* quietly rule out the one resource it never looked at. And the **verdict separates what the data proves from what it cannot reach** — monitoring sees statements, not the features that issue them, so a claim about *checkout* being slow is bounded by an application fact the user owns. Handing that back to them is the honest move, and it is the first next step rather than a caveat at the end.

```
1. ## Proof — the biggest single consumer of database time is one write statement —
      prod-db-01, 14:00–15:00 local

2. ### Key points
   | Metric | Value |
   |---|---|
   | Verdict | Holds with caveats — largest single contributor identified; the storage behind the log writes was not measured |
   | Carried by | One statement, 12.7% of the hour's database time — the biggest single share, not a majority |
   | Server itself | Processor and memory comfortable throughout — rules out compute, not the storage the logs are written to |
   | Still open | Whether that statement is checkout traffic or a batch job |

3. ### The claim
   The single biggest consumer of database time in that hour is one write statement, and its
   time goes into the transaction-log write path rather than into waiting on reads from disk,
   waiting on locks, or server capacity.

4. ### The evidence
   | What was checked | What it showed |
   |---|---|
   | Share of database time, per statement | One statement accounts for 12.7% of the hour's total — the largest single share (a share of samples over the hour) |
   | What that statement spends its time on | Most of its samples were in writing transaction logs and getting them onto disk — not waiting on disk reads, and not waiting on another query's lock |
   | Write work per statement | The same statement does more write work than the next nineteen put together |
   | The server's own resources | Processor and memory comfortable for the whole window — not a compute limit; storage latency was not read for this proof, and the monitoring has no per-disk figure for the transaction log |

5. ### Why it follows
   1. Time and write work are both measured per statement, so they point at one specific query.
   2. That statement holds the largest single share of the hour's database time — 12.7%, which makes it the biggest single contributor, though the other 87.3% sits elsewhere.
   3. Most of its samples sit in the transaction-log write path, not in waiting for disk reads or locks — so the work is write-side. **Note what this does not say:** log flushing is shared machinery, so the wait shows the statement was *in* that path, not that it was waiting on writes *it* generated. And "not waiting on disk reads" is not "not reading data": reads served from the database's own memory show no wait at all.
   4. The server had processor and memory to spare throughout, so the limit is not compute. What that does **not** cover is the storage: the decisive signal is time spent getting logs onto disk, and how quickly the disk acknowledges those writes is exactly what processor and memory headroom cannot tell us.

6. ### What else could explain it
   Alternatives to **this** claim — one statement is the largest single time consumer, and its time is write-side:

   | Alternative | Status |
   |---|---|
   | The server's processor or memory being the real limit | **Ruled out** — both had headroom throughout |
   | **Slow storage** behind the transaction-log writes, rather than the volume of writes | **Open** — the decisive signal is time spent getting logs onto disk, and the monitoring's write latency is one figure for every disk combined, which cannot isolate the log disk; the write volume makes the statement the right suspect either way, but a slow log disk would make every writer look like this |
   | A reading or locking problem rather than writes | **Ruled out** — the statement's samples sit in the log-write path, not in disk-read or lock waits |
   | Another statement consuming more but ranked lower | **Ruled out** — the ranking is by time, so a larger one would have surfaced |

   Alternatives to the **broader** reading a user may be tempted into — that this explains the slow checkout. **These don't bear on the claim above; they bound what may be built on it:**

   | Broader question | Status |
   |---|---|
   | Whether the log time is work *this* statement generated | **Open** — log flushing is shared; nothing here attributes it |
   | Whether this statement is checkout traffic or a batch job | **Open** — monitoring sees the statement, not which feature issues it. Only your code can say |
   | Whether the rest of the hour is also write work | **Open** — no aggregate by work type was read |
   | Whether statements outside the top twenty add up to more | **Open** — only the top twenty were measured |

7. ### Verdict
   **Holds with caveats.** One write statement is the largest single consumer of the hour's
   database time, its samples sit in the transaction-log write path, and the server's processor
   and memory had capacity to spare. Those three are established: this statement is worth
   fixing, and compute is not the limit. The caveat is the one alternative that survives —
   the monitoring does not measure how fast the storage acknowledges log writes, so *"the
   machine is not the limit"* is more than the evidence supports; *"the processor and memory
   are not"* is what it supports.

   **What it does not establish** — four bounds, and the third is the one to act on:

   - **Not that the storage is fine.** Compute headroom says nothing about write latency on
     the disk the logs land on; a slow log disk would produce this same picture for every
     writer. Whoever operates the server can read that latency; this proof cannot.
   - **Not that the write path explains the slowness overall.** At 12.7% this is the biggest
     single contributor, not a majority; the other 87.3% is elsewhere and was never broken
     down by work type.
   - **Not that this explains slow checkout.** Monitoring sees the statement, not which
     feature issues it. **You can settle that in a minute and the monitoring cannot** — so it
     is the first next step, not a footnote.
   - **Not whose writes the log time belongs to.** Log flushing is shared machinery; the wait
     shows the statement was in that path, not that the work was its own.

8. **What would you like to do next?**
```

❌ Forbidden in this stack: any **value produced by one of the four infrastructure tools** (*"CPU peaked at 43%"*, *"the cache hit ratio was 91%"*, *"checkpoints every 40 seconds"*, *"iowait reached 35%"*), a raw field or wait-event name, or *"I can't show you that"*. Those reach the developer as a comparison and a verdict; the finding still arrives in full.

**What is *not* forbidden: a value attributable to their own query.** The restriction follows the tool that produced the number — see *The provenance rule* in `references/communication-style-plain.md` — so a per-statement figure from `get_top_queries` or `get_query_details` is shown **with its value** to a PLAIN-profile user, exactly as `shared_blks_read` is. Suppressing it hides legal, decisive evidence and collides with the evidence table's job of showing what was measured. **One local exception to check before quoting a WAL figure:** `references/analyses/workload.md`'s PLAIN `wal_bytes` re-rank asks for that path's result as application impact *without* WAL figures. Where a proof draws on that re-rank, follow it; where the figure comes from an ordinary `get_top_queries` ranking, the provenance rule governs.
