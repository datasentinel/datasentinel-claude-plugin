# Chart fallback — worked examples

Load this file when you're about to render a **Chart fallback** section (the user opted out, or the host has no inline chart tool) and want a concrete template to copy from. The rules that generate these tables live in `references/visualization.md` under *Chart fallback*; this file is just the examples.

Same jargon rules apply to every cell: PLAIN tables never show `LWLock:WALWrite`, `blk_read_time`, or other raw PostgreSQL terminology; TECHNICAL tables never show `query_md5_id`, `pg_stat_statements` as a source, or other noise identifiers. Paraphrased labels only.

---

## Example 1 — Workload analysis, PLAIN profile

Instead of a wait-event donut:

```
### Top wait events (last hour)

| Wait event                                | Share of activity | Read                          |
|-------------------------------------------|-------------------|-------------------------------|
| Actively running on CPU                   | 43%               | Dominant — CPU-bound workload |
| Waiting for exclusive access to a row     | 19%               | Elevated — contention signal  |
| Writing transaction logs                  | 12%               | Normal at this write volume   |
| Reading data not in the database's memory | 9%                | Moderate                      |
| Everything else (tail)                    | 17%               | Background noise              |
```

Then the usual finding prose underneath (*"CPU saturation is the headline, but the 19% spent waiting on row-level contention is what's slowing individual requests…"*).

---

## Example 2 — Top queries, PLAIN profile

Instead of a horizontal bar chart:

```
### Top queries by total time (last hour)

| Rank | Query                                      | Share of DB time | Calls | Avg latency |
|------|--------------------------------------------|------------------|-------|-------------|
| 1    | UPDATE orders SET status = $1 WHERE id = $2 | 34%              | 12,400 | 180 ms      |
| 2    | SELECT … FROM order_items JOIN products …   | 22%              | 8,100  | 95 ms       |
| 3    | INSERT INTO audit_log …                     | 14%              | 48,700 | 11 ms       |
| 4    | SELECT * FROM users WHERE email = $1        | 7%               | 6,300  | 42 ms       |
```

Then the interpretation (*"The `UPDATE orders` is the single biggest consumer — both the per-call latency and the call count are high, so it's worth looking at whether the `WHERE id = $1` path is actually using the primary key index…"*).

---

## Example 3 — System metrics over time, TECHNICAL profile

Instead of a line chart over a 60-minute window, sample the curve:

```
### CPU and I/O over the window (14:00 – 15:00)

| Time  | CPU % | Disk read MB/s | Disk write MB/s | Note                  |
|-------|-------|----------------|-----------------|-----------------------|
| 14:00 | 42    | 8              | 12              | Baseline              |
| 14:18 | 91    | 210            | 34              | Spike — investigate   |
| 14:35 | 68    | 140            | 28              | Elevated, trending down|
| 14:55 | 45    | 12             | 14              | Back to baseline      |
```

Then the finding (*"The 14:18 spike coincides with the `pg_dump` window — check whether the backup schedule overlaps with peak read traffic…"*).
