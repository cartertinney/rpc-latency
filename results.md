# Latency Results

Round-trip latency for the `poke` RPC command over **10,000 pokes** (warm-up excluded),
compared across Azure IoT Operations SDK dependency versions.

## How to reproduce
> Environment: results depend on the host so **only compare data collected on the same machine/setup**. Recommend using a non-burstable cloud VM for testing to avoid thermal throttling, background tasks, CPU boosts and other confounds.

1. Deploy the broker: `./deploy-mq.sh`
2. Run 10,000 pokes: `./run_test.sh 10000` (builds release, runs executor +
   invoker, stops the executor when done).
3. Record the stats (mean / median / p99 / variance / std dev) from the invoker's
   end-of-run output.
4. Repeat each version pair **3 times** (results are host-sensitive; comparing
   across runs shows the between-run spread and guards against transient drift).

To test a different version pair, use the helper script to update both the
[`Cargo.toml`](Cargo.toml) pins and the lockfile:

```bash
./set-versions.sh <mqtt-version> <protocol-version>   # e.g. 1.1.0 1.0.1
```

## Results

> These results were from a **Standard_F4s_v2 Azure VM** with Ubuntu 22.04


### Summary (averaged across runs)

| `azure_iot_operations_mqtt` | `azure_iot_operations_protocol` | Mean (ms) | Median (ms) | p99 (ms) | > 10 ms (%) | Between-run std of mean (ms) | Notes |
| --------------------------- | ------------------------------- | --------- | ----------- | -------- | ----------- | ---------------------------- | ----- |
| 1.1.1                       | 1.1.0                           | 2.043     | 1.992       | 3.088    | 0.0         | 0.016                        | Post-2607 |
| 1.1.0                       | 1.0.1                           | 2.029     | 1.982       | 3.016    | 0.0         | 0.010                        | 2607 Release |
| 1.0.2                       | 1.0.0                           | 22.342    | 29.115      | 44.040   | 50.2        | 0.092                        | Pre-2607 |

### Per-run detail

| `azure_iot_operations_mqtt` | `azure_iot_operations_protocol` | Run | Mean (ms) | Median (ms) | p90 (ms) | p99 (ms) | Max (ms) | > 10 ms (%) | Std dev (ms) |
| --------------------------- | ------------------------------- | --- | --------- | ----------- | -------- | -------- | -------- | ----------- | ------------ |
| 1.1.1                       | 1.1.0                           | 1   | 2.026     | 1.983       | 2.437    | 2.981    | 44.269   | 0.0         | 0.552        |
|                             |                                 | 2   | 2.057     | 1.995       | 2.455    | 3.259    | 44.247   | 0.0         | 0.826        |
|                             |                                 | 3   | 2.047     | 1.999       | 2.450    | 3.025    | 44.061   | 0.0         | 0.807        |
| 1.1.0                       | 1.0.1                           | 1   | 2.039     | 1.987       | 2.442    | 3.040    | 46.766   | 0.0         | 0.837        |
|                             |                                 | 2   | 2.020     | 1.972       | 2.413    | 2.987    | 44.777   | 0.0         | 0.799        |
|                             |                                 | 3   | 2.028     | 1.987       | 2.436    | 3.022    | 42.316   | 0.0         | 0.543        |
| 1.0.2                       | 1.0.0                           | 1   | 22.268    | 41.487      | 43.011   | 43.978   | 84.606   | 50.0        | 20.443       |
|                             |                                 | 2   | 22.445    | 41.698      | 43.016   | 43.978   | 83.744   | 50.5        | 20.433       |
|                             |                                 | 3   | 22.314    | 4.161       | 43.111   | 44.164   | 90.400   | 50.0        | 20.491       |

### Distribution — Nagle enabled (Pre-2607: 1.0.2 / 1.0.0)

Bucketed round-trip latency (bucket percentages averaged across the 3 runs above).
The bimodal split — a fast path plus a ~40 ms delayed-ACK (Nagle) stall cluster —
is why the mean (~22 ms) and averaged median (~29 ms) describe latencies that
essentially no request experiences; `> 10 ms (%)` (~50%) and this histogram are
the honest views.

```mermaid
xychart-beta
    title "Nagle enabled — Pre-2607 (1.0.2/1.0.0) — round-trip latency, 10k pokes"
    x-axis ["0-2", "2-5", "5-10", "10-20", "20-30", "30-40", "40-50", "50+"]
    y-axis "Requests (%)" 0 --> 60
    bar [44.2, 5.7, 0.0, 0.0, 0.0, 0.0, 50.0, 0.2]
```

### Distribution — Nagle disabled (2607: 1.1.0 / 1.0.1 and Post-2607: 1.1.1 / 1.1.0)

Same buckets, averaged across each version's 3 runs. With Nagle disabled the
~40 ms stall cluster is gone entirely — a single fast region under 5 ms
(`> 10 ms` ≈ 0%). The two releases are essentially identical, confirming no
regression across the version bump.

```mermaid
xychart-beta
    title "Nagle disabled — 2607 (1.1.0/1.0.1) — round-trip latency, 10k pokes"
    x-axis ["0-2", "2-5", "5-10", "10-20", "20-30", "30-40", "40-50", "50+"]
    y-axis "Requests (%)" 0 --> 60
    bar [52.6, 47.4, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
```

```mermaid
xychart-beta
    title "Nagle disabled — Post-2607 (1.1.1/1.1.0) — round-trip latency, 10k pokes"
    x-axis ["0-2", "2-5", "5-10", "10-20", "20-30", "30-40", "40-50", "50+"]
    y-axis "Requests (%)" 0 --> 60
    bar [51.2, 48.7, 0.1, 0.0, 0.0, 0.0, 0.0, 0.0]
```

## Analysis

### Headline

Disabling Nagle's algorithm (the 2607 change) is the dominant factor in RPC
round-trip latency. With Nagle **enabled** (Pre-2607), ~50% of requests were
stalled in a ~40 ms cluster; with it **disabled** (2607 and Post-2607) that
cluster disappears entirely.

| Metric | Nagle enabled (Pre-2607) | Nagle disabled (2607) | Improvement |
| ------ | ------------------------ | --------------------- | ----------- |
| Mean   | 22.34 ms                 | 2.03 ms               | ~11× |
| p99    | 44.04 ms                 | 3.02 ms               | ~15× |
| `> 10 ms` | 50.2%                 | 0.0%                  | ~50 pp |

### Why the bimodal split

Requests are back-to-back with no inter-poke delay, so a new small write often
lands while the previous exchange's data is still unacknowledged. With Nagle on,
that write is held until an ACK arrives — and the peer's **delayed-ACK** timer
(~40 ms) frequently supplies it, producing the ~40 ms stall cluster. Disabling
Nagle (TCP_NODELAY) sends the segment immediately, collapsing the distribution to
a single fast region under 5 ms.

### Metric caveats this data exposes

- **Mean is fictional under bimodality.** The Pre-2607 mean (~22 ms) sits between
  the two clusters at a latency essentially no request experiences.
- **Median is unstable near a 50/50 split.** Pre-2607 run medians were 41.5, 41.7,
  and **4.2 ms** — the 50th percentile flips clusters with tiny run-to-run wobble.
- **The robust views** are `> 10 ms (%)` (steady at ~50% for Pre-2607, ~0% otherwise)
  and the histogram, which is why they were added.

### Version bump (2607 → Post-2607)

2607 and Post-2607 are statistically indistinguishable (mean 2.03 vs 2.04 ms, p99
3.02 vs 3.09 ms, both ~0% over 10 ms) — the fix held with no regression.

### Confidence

Runs are highly repeatable on the dedicated VM: between-run std of the mean is
0.010–0.092 ms across all versions, far smaller than the version-to-version
differences, so the conclusions are not measurement noise.
