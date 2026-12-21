# System / host analysis

Determination of whether the **host machine** — not PostgreSQL itself — is the bottleneck: CPU saturation, memory exhaustion, swapping, network pressure, and overall host load. *"Is the server CPU-bound?"*, *"is the host running out of memory?"*, *"is it swapping?"*, *"is the machine maxed out or is it the database?"*, *"why is everything slow even though no single query looks bad?"*

This file covers the procedure and the output shape. Cross-cutting rules (time-window handling, identifier suppression, charts, next-step menu, profile style, the analytics reading gate) live in the main `SKILL.md` and the other reference files — don't restate them here, just follow them.

> 🛑 **Entry gate — this analysis is TECHNICAL-only.** Host resources are its entire subject, and a
> PLAIN cannot act on any of them. Full rule: `SKILL.md` → *Infrastructure metrics — PLAIN
> restriction*.
>
> **If the active profile is PLAIN, stop here — do not run this funnel and do not read further.**
> Ask what the application is actually experiencing (*"are queries timing out, running slowly, or
> failing?"*) and route on the answer: slow or timing out → `workload.md`, or `io.md` if the angle is
> disk; a fault with unknown cause → `diag.md`. Both of those call `get_system_metrics` inside their
> own batches, so the developer still gets the host verdict — as a verdict, per
> `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement*.
>
> Ask the question; don't announce a restriction. *"You don't have access to host metrics"* is
> forbidden — it is both untrue and unhelpful. Everything below assumes TECHNICAL.

## When to use this

- The user asks whether the **host / server / machine** is the bottleneck — CPU, memory, swap, network, or general load — as opposed to a specific query or wait event.
- The user reports the instance is **slow across the board** with no single obvious query culprit, or a host-level alarm fired (high load average, memory pressure, swap activity).
- A `workload.md` analysis classified the window as **CPU-bound** (active running time dominates, waits minimal) and the user wants to confirm the host CPU is actually saturated and attribute it.
- The user is doing **capacity / sizing** work — *"is this box big enough?"*, *"are we close to the memory ceiling?"*, *"how much headroom is left?"*

If the angle is specifically **disk / storage** (reads, writes, `iowait`, storage saturation), use `io.md` — it owns the storage-stack funnel and reads the host disk as its corroboration step. This file covers the *non-disk* host resources (CPU, memory, swap, network, load) plus disk only as one of several host axes; when disk turns out to be the whole story, hand off to `io.md`. If the user wants database-level activity (waits, queries, blocking), use `workload.md` / `real-time.md`.

## The funnel (the spine of this analysis)

This analysis runs the usual chain **in reverse**. The other single-instance files start from the database (wait events) and corroborate against the host; here the host *is* the subject, so the order is **confirm host pressure → attribute it to database activity → rule out the alternative.** Four tools:

1. **`get_system_metrics`** — *confirm (host)*. The spine. CPU (user/system/iowait/idle), memory (used/free/cached, and crucially **swap activity**), network, disk, and load. This is the gate: is any host resource actually saturated over the window?
2. **`get_workload`** — *attribute (is the DB the cause?)*. If the host is busy, is PostgreSQL the one consuming it? A CPU-saturated host with heavy active-running session load points at the database; a CPU-saturated host with idle PostgreSQL points at *something else on the box* (a co-tenant process, a backup job, a cron task).
3. **`get_top_queries`** — *attribute (which work?)*. When the database is the cause, which queries are driving the CPU consumption (`by total_time`), or — when the pressure is memory — which statements are **hitting the `work_mem` cap** (`by temp_blks_written`). Read that second ranking for what it is: a statement that spills is one whose sort or hash *exceeded* its memory allowance and went to disk, so it is **not** the one consuming host memory; the memory consumers are the statements that stayed within a large `work_mem` × several operations × many backends, which no ranking exposes directly. Raising `work_mem` for the spillers on a host that is already swapping deepens the swap.
4. **`get_postgresql_metrics`** — *contextualise (config vs host)*. Connection count and the memory GUCs (`shared_buffers`, `work_mem`, `hash_mem_multiplier`, `maintenance_work_mem`, `autovacuum_work_mem`; `max_connections` comes from the connection aggregates, not the parameter set) — a memory ceiling is often `work_mem` (× `hash_mem_multiplier` for hashes) × concurrent operations × backends, or too many connections, not a leak.

The defining question of this file is step 2's fork: **is the host pressure caused by PostgreSQL, or by something else on the machine?** That fork decides everything downstream — and it's the question none of the other files ask, because they assume the database is the subject.

## How to read host metrics (read before interpreting)

- **CPU: split user vs system vs iowait vs idle — the split is the diagnosis.**
  - High **user** CPU = processes doing actual computation (for a DB host, usually PostgreSQL running queries) → CPU-bound, attribute to queries (step 3).
  - High **system** (kernel) CPU = syscall/context-switch overhead — often too many connections, heavy process churn, or network/IO syscalls.
  - High **iowait** = the CPU is idle *waiting on disk* — that's not a CPU problem, it's a storage problem → hand off to `io.md`. **The converse does not hold:** low iowait never clears storage on its own. The kernel's own documentation calls iowait an unreliable figure — it is only accumulated while a CPU is otherwise idle, so on a busy many-core host a handful of disk-bound backends disappear into the user/system share. Storage is cleared by the disk latency and throughput figures of the same call (and by the `IO:*` wait share in `get_workload`), never by "iowait was 3%".
  - Low idle across all of the above = genuinely saturated. A single near-100% core on a many-core box may just be one hot query; sustained high load across all cores is real saturation.
- **Memory: free memory near zero is normal and not a problem by itself.** Linux uses spare RAM for page cache; "free" being low while "cached" is high is healthy. The headroom figure is **`mem_available`** (the kernel's `MemAvailable`: what can be handed out without swapping, page cache that can be dropped included) — read that, not `mem_free`. The real pressure signals are **swap activity** (the system is paging to disk — almost always bad for a DB) and a shrinking page cache forcing more physical reads. Read swap in/out rate, not just swap used; a little swap *used* but no swap *activity* is benign.
- **Swapping is the loudest memory signal.** Active swap in/out on a database host degrades everything and means the **resident memory demand exceeds RAM** (not "committed memory" — Linux overcommit accounting is a different quantity, and a host can swap with commit well under RAM, or run with commit far above it and never swap) — frequently `work_mem` × `hash_mem_multiplier` (2.0 since PostgreSQL 15) across many concurrent sorts and hashes, `shared_buffers` oversized relative to RAM, or too many connections each with their own memory. The lever is configuration (step 4), not "add RAM" by default. `swap_in` / `swap_out` are **bytes** per minute, not pages: convert before quoting them. The field meanings and the agentless zeros are in `references/tools.md` → *Fields that are not what their name suggests* (the `get_system_metrics` rows); the reading rule is below.
- **Two ways to have no memory data, and they read differently.** An **empty** `server` section means no OS monitoring at all — no agent on the host and no `system_stats` extension — so nothing about the host can be said. A **present** section on an **agentless** instance comes from the `system_stats` extension: CPU, load and the memory totals are real, but `mem_perc`, `swap_perc`, `mem_active`, `mem_inactive`, `mem_shared`, `mem_buffers`, `swap_in` and `swap_out` are always 0 and `mem_available` merely repeats `mem_free`. There, say that swap activity and the memory breakdown were **not collected** — never that memory is healthy, and never read the repeated `mem_free` as `MemAvailable` headroom. ❌ Forbidden: *"no swap activity — memory healthy"* on an agentless host; the correct line is *"swap activity is not collected on this host; memory headroom cannot be assessed from here"*.
- **Load average is context, not a verdict — and only the 1-minute figure exists.** The platform collects **`load_avg_1m` alone**, rounded to a whole number; there is no 5- or 15-minute value and therefore no trend to read from it. A load near the core count means roughly one runnable-or-waiting task per core; well above it means tasks are queuing. But Linux load counts **runnable *and* uninterruptible-sleep (disk-wait) tasks**, so it is not a run queue: a high load with high iowait or high disk latency is a *disk* story, not a CPU one — read it against the CPU split, never alone. And compare it to **cores**, not threads: `cores` / `cpus` from the same call count sockets and cores, and SMT siblings are not extra capacity, so "load 16 on 8 cores with 16 threads" is a saturated host, not a half-idle one.
- **Filesystem capacity is a separate axis from disk I/O.** `get_system_metrics` also returns a `file_systems` snapshot (per-mount total/used/free/percent). A filesystem can be I/O-idle yet dangerously full — flag any mount at/above ~85% used (critical ≥ ~95%; both are **rules of thumb**, not PostgreSQL thresholds — label them as such), and call out the data and WAL/PostgreSQL mounts specifically: a full data filesystem makes writes fail with an error (no corruption — the transaction aborts), and a full `pg_wal` filesystem makes the server **PANIC and shut down**, which is why the WAL mount gets the lower tolerance. This is capacity, not throughput; don't conflate it with the iowait/latency disk analysis. Two snapshot limits: it's *latest-state*, so no fill rate or time-to-full can be derived from it (pair with windowed WAL growth from `get_postgresql_metrics` when the WAL mount is the concern), and over a **past** window it reflects the mounts as they are *now*, not as they were then — say so explicitly when the question is historical, and don't use a healthy current snapshot to rule out a past disk-full.
- **Session load running on CPU is a proxy, not a CPU measurement.** The `CPU` share in `get_workload` is the platform's pseudo-event for sessions running on CPU (`references/tools.md` → *Wait-event names — spelling by version*): it is a share of sampled session time, and it says nothing about *how much* of the host's CPU PostgreSQL took. So a high running-on-CPU share **corroborates** a saturated host — the sessions were competing for CPU — and attributes the pressure to the database by coincidence of timing and magnitude; it never measures PostgreSQL's share of the CPU. Write *"session load tracks the CPU saturation"*, not *"PostgreSQL used 78% of the CPU"*.
- **The fork: host busy + PostgreSQL busy vs host busy + PostgreSQL idle.** This is the heart of the analysis. If `get_workload` shows heavy session load matching the host pressure, the database is the consumer — attribute and tune it. If PostgreSQL is nearly idle while the host is saturated, the cause is **off-database** (another service on the box, a backup, a noisy neighbour on shared infrastructure) and the recommendation is to look outside PostgreSQL — Datasentinel can't see non-PostgreSQL processes, so say so plainly rather than inventing a database cause.
- **Network is rarely the bottleneck but cheap to rule out.** High network throughput usually just reflects query result volume; saturation is uncommon but worth a glance for replication-heavy or bulk-export workloads.
- **What the host tool cannot see.** No hypervisor steal time (a noisy neighbour on shared infrastructure shows up only as unexplained slowness at modest user CPU — name the possibility, don't assert it), no per-device disk latency (all block devices are combined — `io.md` owns what can still be read), no process list. When the fork lands on "something else on the box", these gaps are why the recommendation is a host-level look, not a database one.
- **When swapping or memory exhaustion is confirmed, the kernel side has levers too** — name them for the DBA as pointers, not as the fix: `vm.overcommit_memory = 2` with `vm.overcommit_ratio` (or `vm.overcommit_kbytes`) sized to the host, which **lowers** the chance of the OOM killer by turning most over-allocation into an allocation error PostgreSQL can report — it does not remove it; the postmaster's `oom_score_adj` at -1000, with `PG_OOM_ADJUST_FILE` / `PG_OOM_ADJUST_VALUE` in its environment so the backends start back at 0 (they inherit the -1000 otherwise, and the OOM killer then takes another process on the host), so a backend rather than the postmaster is the kill candidate; huge pages sized from `shared_memory_size_in_huge_pages` (PostgreSQL 15+; in the collected set from an agent with the `Preset Options` pattern); and transparent huge pages set to `never` (the PostgreSQL documentation discourages them for database hosts). Three things travel with the huge-page pointer. The huge-page pool sits **outside** the commit limit, so on a host that has one, strict overcommit is sized from RAM minus the pool. Huge pages back **shared memory only** (the main shared memory segment, `shared_buffers` above all): `work_mem` and every other per-backend allocation stay on normal pages, so on a host swapping because of per-query memory they are no remedy. And `huge_pages = try`, the default, falls back to normal pages silently while `on` makes startup fail when the pool is short, so the collected setting never shows whether huge pages are in use — read `huge_pages_status` (PostgreSQL 17+) from the collected set when the agent has the `Preset Options` pattern (`references/tools.md` → *Fields that are not what their name suggests*, the collected-parameters row); an older agent does not return it, and then it is the user's check — `SHOW huge_pages_status`, or the host's `/proc/meminfo` — never the `huge_pages` parameter itself. ❌ Forbidden: turning "swap is bad for a database" into "remove the swap" — a host with no swap trades a slow database for an OOM-killed one; the fix is the memory demand, not the safety net.
- **The per-tool `analysis_guide` wins** over the heuristics above when they conflict — `SKILL.md` → *Interpreting analytics responses*.

## Procedure

1. **Identify the instance** — follow the *Choose an instance* workflow in `SKILL.md` if it isn't already known. Note: `get_system_metrics` reports the **host**; if several instances share a host, the host metrics reflect all of them, not just the chosen instance — call this out when relevant.

2. **Clarify the time window.** The standard rule — `SKILL.md` → *Step 3 — Choose an instance*, *Time window check* — applies unchanged.

   **No tool call until the window is confirmed** — given now, or inherited from this session's last confirmed window when the request continues that analysis, which counts as confirmed and is not re-asked (`SKILL.md` → *Time window check*).

3. **Gate — fire `get_system_metrics` first, on its own.** Read the CPU split, memory + swap, network, disk, load, and the `file_systems` capacity snapshot over the window. Decide which resource (if any) is under pressure, using *How to read host metrics* above. A near-full filesystem (especially the data or WAL mount) is a finding in its own right — surface it even when CPU/memory/I/O look fine.
   - **No host resource saturated** → say so in one line; the host has **compute** headroom, so a "why slow" problem lives in the database (point to `workload.md`) or storage (`io.md`), not the host. Don't run the attribution batch (steps 4–6) just to fill a scaffold. Say "compute headroom", not "the host is not the problem": low iowait does not clear storage (see *How to read host metrics*), and `io.md` is where that gets settled.
   - **iowait is the dominant CPU component, or disk latency is high** → this is a storage problem wearing a host costume. Hand off to `io.md` (reuse this `get_system_metrics` result as its corroboration step) rather than continuing here.
   - **The `server` section is empty, or the instance is agentless** → read *Two ways to have no memory data* before writing a word about memory or swap: say what was not collected, and keep the verdict to what the present fields support.
   - **Arriving from a workload analysis** that classified the window CPU-bound → you may already have a `get_workload` result; reuse it.

4. **Fire the attribution batch in parallel** — once a non-iowait host resource is confirmed under pressure, one batch (within the parallel cap of 5), same window:

   `get_workload` · `get_top_queries` (by `total_time` for CPU, or `temp_blks_written` if the pressure is memory — remembering that this ranks the statements that *hit* the `work_mem` cap, not the ones holding memory; see funnel step 3) · `get_postgresql_metrics`.

   State the `get_top_queries` ranking choice in one short sentence (the user can't infer it — see the *narrow exception* in `SKILL.md`). Read each response's `context` (sections, then analysis_guide) before its `metrics`.

5. **Resolve the fork.** From `get_workload`: is PostgreSQL consuming the saturated resource, or is it idle while the host is busy?
   - **PostgreSQL is the consumer** → attribute to queries (step 4's `get_top_queries`) and configuration (step 4's `get_postgresql_metrics`), and recommend at the database layer.
   - **PostgreSQL is idle / light** → the cause is off-database. Say so directly: the host is under pressure but PostgreSQL isn't the consumer, so the culprit is another process on the machine that Datasentinel doesn't monitor. Recommend checking host-level process accounting / co-tenant services. Don't manufacture a database explanation.

6. **If the batch is empty despite host pressure**, that itself resolves the fork toward off-database — PostgreSQL had little activity while the host was busy. Report it as the finding.

7. **Synthesise** using the template below. Each section title is a **Markdown `###` heading on its own line**, prose on the next line. Omit any section with nothing meaningful.

   ```markdown
   ## System / host analysis — <instance>, <HH:MM>–<HH:MM> local

   ### Key points
   2–6 headlines — label, value, qualifier. See *Key points* in `references/visualization.md` for the mandatory rendering (metric cards with charts on; two-column Markdown table with charts off). Always first.

   ### Key findings   ← TECHNICAL chat only
   One `#### <N> — <headline>` sub-block per headline finding, most impactful first: the heading, a two-column `Evidence | Action` table, then a `> ### Expected gain` blockquote closing it. Opens the textual summary; the sections below are its evidence. (A PLAIN response replaces this and the scaffold with the numbered findings sections — see below.)

   ### Host verdict
   The one-line answer: which resource (if any) is saturated, and — the decisive part — whether PostgreSQL is the cause or something else on the box.

   ### CPU
   The user / system / iowait / idle split and what it implies. If iowait dominates, say it's a storage story and point to io.md.

   ### Memory & swap
   Available (the headroom figure) vs cached vs free (with the "low free is normal" framing), and swap activity — the real memory signal. Memory and swap figures scaled (`2.14 GB available`, `12 MB/min swapped out`), never the raw bytes the tool returns (`SKILL.md` → *The units pass*). Tie to config if swapping. On an agentless host or an empty server section: what was not collected, stated, not a healthy verdict.

   ### Attribution — is it PostgreSQL?
   The fork: heavy DB session load matching the host pressure (→ database cause, name the queries) vs idle PostgreSQL on a busy host (→ off-database cause).

   ### Configuration context
   Connection count and memory GUCs (shared_buffers, work_mem, max_connections) — when a memory ceiling traces to config rather than a leak.

   ### Network & load
   Only if notable — 1-minute load average vs core count (read with the CPU split; it is the only load figure collected), network throughput.
   ```

   **Profile rendering.** The scaffold above is the TECHNICAL layout, and for this analysis it is the only one — the entry gate at the top of this file means a PLAIN-profile user never reaches it. The TECHNICAL half of `references/communication-style-core.md` → *Rendering an analysis scaffold per profile* applies; its PLAIN half does not.

   **No PLAIN rendering exists for this scaffold** — the entry gate at the top of this file means a PLAIN-profile user never reaches it. When a PLAIN-profile user's host question is redirected to `workload.md`, `io.md`, or `diag.md`, the host verdict they receive is written from ladder 1 in `references/communication-style-plain.md` → *Infrastructure metrics — verdict, not measurement*, not from this scaffold.

8. **Offer next steps** — 2–4 concrete options tied to what the host showed:
   - If CPU-bound and PostgreSQL is the consumer → drill the top CPU query's plan (`query.md` via `get_query_details`) to cut its work.
   - If swapping / memory-bound traced to config → suggest reviewing `work_mem` and `hash_mem_multiplier` (scoped to a role or a statement with `SET LOCAL`, rather than global — and *lower*, not higher, for the spilling statements while the host swaps), `shared_buffers`, or connection count; offer to re-check after a change. Hand off to `config.md` for the parameter review itself. Step 4's `get_postgresql_metrics` already returned the current `work_mem`, `hash_mem_multiplier` and `shared_buffers`: the review starts from those collected values, never from a request that the user supply them (`references/tools.md` → *The two parameter sections*).
   - If iowait was the real story → hand off to the I/O funnel (`io.md`), reusing this result.
   - If the host is busy but PostgreSQL is idle → recommend host-level investigation outside Datasentinel (process accounting, co-tenant services); there's no database next step to offer, and saying so is the honest answer.
   - If the host has headroom → point back to `workload.md` (database) as the place the slowness actually lives.
   - Both standing report options stay in the menu (`SKILL.md` → *The closing-block invariant*).

## Charts

Charts sit in block 3 of the Response stack (after the Key points widget, before the textual summary — see `SKILL.md`). **Don't emit a chart `show_widget` call before the Key points widget.** For the host analysis, convey the following — **pick the most relevant chart type for each** (see *When and how* in `references/visualization.md`; don't default to one type):

- CPU over the window, ideally stacked by user / system / iowait / idle (from `get_system_metrics`) — the split is the diagnosis, so a stacked area/line reads best.
- Memory used vs cached vs free, and swap activity, over the window (from `get_system_metrics`).
- Active session load over the same window (from `get_workload`) — placed alongside the CPU chart, this *is* the attribution fork made visible.
- Top queries by the chosen metric (from `get_top_queries`) when the database is the consumer.

Cap at 4 charts per response; offer the rest as follow-ups.

## Full response stack — worked example (TECHNICAL, charts on)

```
1. ## System / host analysis — pg-crm-3330@:9342, 14:00–15:00 local
   (PostgreSQL 16, local agent — so the memory and swap fields are collected)

2. show_widget call — Key points metric cards (single call, 5 cards):
     "CPU — 94% busy, 78% user — CPU-bound"
     "iowait — 3%, disk latency low — storage not implicated"
     "Swap — no activity, 9 GB available of 32 — memory healthy"
     "Attribution — AAS 11, mostly running on CPU — tracks the CPU saturation"
     "Top CPU query — SELECT … aggregate over events — 41% of query time"
   ↑ Block 2. First widget call. MUST precede any chart. "Storage not
     implicated" needs the latency figure beside iowait — iowait alone never
     clears storage. "Memory healthy" is legal only because this host has an
     agent; on an agentless host the card reads "swap activity not collected".

3. show_widget — Stacked area: CPU by user/system/iowait/idle
4. show_widget — Line: active sessions over the window (the attribution fork)
5. show_widget — Line: memory used/cached/free + swap
6. show_widget — Horizontal bar: top queries by total_time
   ↑ Block 3. Up to 4 charts.

7. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

8. ### Host verdict
   The host is CPU-bound (94% busy, mostly user CPU) and the database workload tracks it — not a storage or off-database issue.

9. ### CPU
   78% user / 13% system / 3% iowait, disk latency low — computation-bound; storage cleared by the latency figure, not by the iowait alone. Load 1m 14 on 8 cores — tasks queuing for CPU.

10. ### Memory & swap
    9 GB available of 32; free low but cached high (normal); no swap activity — memory is healthy.

11. ### Attribution — is it PostgreSQL?
    AAS 11 with most samples running on CPU, rising and falling with the CPU curve — the sessions were competing for the CPU; one aggregate query dominates. (A proxy: it tracks the saturation, it does not measure PostgreSQL's share of it.)

12. ### Configuration context
    180 connections against max_connections 200 (minus the reserved slots) — high but not the CPU driver here; the aggregate query is.

13. **What would you like to do next?**
```

Both stacks in this file are **TECHNICAL** renderings — there is no PLAIN variant, because the entry gate redirects that profile before the funnel runs.

## Full response stack — charts off

```
1. ## System / host analysis — pg-crm-3330@:9342, 14:00–15:00 local

2. ### Key points
   | Metric        | Value                                                  |
   |---------------|--------------------------------------------------------|
   | CPU           | 94% busy, 78% user — CPU-bound                         |
   | iowait        | 3%, disk latency low — storage not implicated          |
   | Swap          | no activity, 9 GB available of 32 — memory healthy     |
   | Attribution   | AAS 11, mostly running on CPU — tracks the CPU saturation |
   | Top CPU query | SELECT … aggregate over events — 41% of query time     |
   ↑ Two-column Markdown table. First ### block under the ## header. 2–6 rows.

3. ### Key findings
   #### 1 — <headline>
   | Evidence | Action |
   > ### Expected gain
   ↑ Opens the textual summary. One #### sub-block per headline finding, most
     impactful first — heading, two-column table, gain blockquote; never four
     columns on one row. The sections below are its evidence, each rendering as
     its own table.

4. ### Host verdict
   One-line answer, including the PostgreSQL-vs-off-database fork.

5. Scaffold sections (### CPU, ### Memory & swap,
   ### Attribution — is it PostgreSQL?, ### Configuration context, ### Network & load).
   Where a chart would have sat, embed an inline `### Key observations`
   fallback table inside the relevant section (see *Chart fallback* in `references/visualization.md`).

6. **What would you like to do next?**
```

**Placement rule.** `### Key points` is the first `###` block under the `##` header, as everywhere (`SKILL.md` → *Response stack — fixed order*). The *Host verdict* — especially the PostgreSQL-vs-off-database fork — is the line the user most wants, but it still sits under Key points, not above it.
