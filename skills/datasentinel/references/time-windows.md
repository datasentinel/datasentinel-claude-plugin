# Time window selection — detailed reference

The core rule (also summarised in SKILL.md): **never default a time window silently.** If the user hasn't given one, ask. Load this file when the user's time reference is ambiguous — a single point in time, a vague phrase, or anything that doesn't give you both a start and an end — and for the one case that is *not* ambiguous but is routinely mishandled: a follow-up that inherits the window of an earlier result (*"same window as before"*, a drill-down), which is reused **without a second question**.

---

## Pre-call checklist

Before every tool call that takes `from_time` / `to_time`:

1. **Did the user give a single point in time?** (*"at 3am"*, *"around 5:30"*, *"when the alert fired at 14:47"*)
   → Present the ±10 / ±20 / ±30 min options below. Wait for confirmation. No tool call yet.

2. **Did the user give an explicit range?**
   → Verify it's ≤ 24 hours. If longer, ask to narrow.

3. **Is `from_time` in the past?**
   → `from_time` must be strictly less than the current time. Reject future starts and ask for a past time. If `to_time` extends slightly into the future (window ending "now"), cap it silently at the current time and mention it.

---

## Single point in time — the three window options

When the user names a single moment, offer three symmetric windows and wait for their choice before calling anything:

| Option | Window |
|---|---|
| **1** | ± 10 min — `T−10` to `T+10` |
| **2** | ± 20 min — `T−20` to `T+20` |
| **3** | ± 30 min — `T−30` to `T+30` |

Example prompt:

> You mentioned **3:00 AM**. Which time window would you like to analyse?
> - **1** — 02:50 → 03:10 (± 10 min)
> - **2** — 02:40 → 03:20 (± 20 min)
> - **3** — 02:30 → 03:30 (± 30 min)

Wait for their reply. No tool call until the window is confirmed.

---

## Common traps

These are the shapes most likely to trick you into skipping the confirmation step. Handle each as shown.

### *"What happened at 14:47?"* — single point

Show the three ±10 / ±20 / ±30 options. Don't silently default to ±10 because it "feels right".

### *"Check the slowdown yesterday evening"* — vague range

"Yesterday evening" isn't a range. Ask for explicit `from_time` and `to_time` before proceeding.

### *"Do a complete analysis of instance X"* / *"analyse this DB"* — no window

Phrases like *complete*, *full*, *everything* do not imply a time window. Ask for `from_time` and `to_time` before any analytics call. This is the single most common way the skill fails.

### A window confirmed earlier in this session — reuse it, name it, don't re-ask

A follow-up that continues the analysis **inherits the last window the user gave or confirmed**: drilling into the busiest instance of a fleet ranking, into a query, a table or a wait seen in a result, picking a next-step menu option, *"same window as before"*, *"over the same window"*, *"now do billing-db"*, *"drill into queries"*. The window is known, so the time-window check is satisfied — **do not ask again**. The user sees it in the one-sentence pre-call statement (`SKILL.md` → *Pre-call display*), which fires because the instance or the analysis changed, and that sentence is where they correct it:

> Checking session activity, top queries, lock contention, and table hot spots on `pg-crm-3722@:9342` for 2026-10-21 10:00–11:00 local, the window of the fleet ranking.

For a PLAIN-profile user the same sentence in plain words, still naming the instance and the window:

> I'm going to check what `pg-crm-3722@:9342` — the busiest one in that ranking — was doing between 10:00 and 11:00 on 2026-10-21: overall activity, the most expensive queries, any lock contention, and the busiest tables.

It is a statement, not a question — no *"does that work?"*, no *"still good?"*, no waiting for a reply. A user who meant another window says so, and the new phrase goes through the rules above. The concern this used to guard against — the user forgot what *"before"* was — is answered by the sentence naming the window, not by a round-trip.

**Ask anyway, in these cases only:**

- **No window was ever confirmed this session.** The earlier result was a live snapshot, a present-tense fleet ranking (*"busiest right now"*) or an inventory listing, whose windows are computed, not given by the user. A historical drill-down from a live result needs a window of its own; a live drill-down from a live result stays live (`references/analyses/real-time.md`).
- **The follow-up carries its own time reference** — *"and yesterday?"*, *"this morning"*, *"at 14:47"*. It replaces the inherited window and is handled by the rules above: vague → ask, single point → the three options, explicit → use as given.
- **The follow-up needs a second window** — a comparison (`references/analyses/compare.md`). The inherited window is the **comparison** window, the one just analysed; the **baseline** is asked.

❌ **Forbidden:** *"I'll use the same window as before: 10:00–11:00. Does that work?"* after the user picked *drill into the busiest instance* from a fleet menu whose window they had just given. The window goes into the pre-call sentence and the batch fires.

❌ **Forbidden, the single-instance form:** *"Use the same instance, `pg-crm-3722@:9342`, and 2026-10-22, 10:00–11:00 local time, for the WAL-generation and checkpoint analysis?"* after the user answered **3** to a next-step menu whose third line was *Investigate WAL generation and checkpoint behaviour behind the accounts UPDATE*. Observed in the field. The menu was built for that instance and that window; picking a line is the confirmation of both, so the reply is the pre-call sentence naming them and the WAL batch — not a question about either. The same holds for every line of a menu built on a single-instance result that stays on that instance and window: the I/O path, the lock episode, the WAL story, a query drill-down — and the standing report lines, whose instance and *"this period"* are the ones on screen (`SKILL.md` → *Choose an instance*, step 9). A line that moves to another instance (a standby, a cohort) or names a new window goes through the usual rules.

### `from_time` in the future — reject

Explain that analysis only works on past data and ask for a valid past time. Don't try to "fix" it silently.

---

## Local vs UTC

**Always default to local time** (`utc_time = false`). Never ask the user whether they meant local or UTC — assume local.

Set `utc_time = true` only if the user **explicitly** says they're providing UTC (or names another timezone offset). Examples that flip it to UTC:

- *"between 14:00 and 15:00 UTC"*
- *"from 09:00Z to 10:00Z"*
- *"around 3am UTC last night"*

Anything else is local. Do not probe, do not confirm, do not add a "(local time)" disclaimer in pre-call narration.

The **real-time analysis workflow** is the one documented exception (`diag.md` and `maintenance.md` borrow it, flagged, for their "now" cases): its windows are computed from the current UTC timestamp, not from user input, so the sampled-metric calls run with `utc_time = true`. One carve-out inside it: the previous-completed-hour fallback for `get_top_tables` is computed in **local** time with `utc_time = false`, because table snapshots sit on the local hourly grid — see `references/tools.md` → *Real-time relation routing*.
