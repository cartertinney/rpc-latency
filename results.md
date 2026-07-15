# Latency Results

Round-trip latency for the `poke` RPC command over **10,000 pokes** (warm-up excluded),
compared across Azure IoT Operations SDK dependency versions.

## How to reproduce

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

### Summary (averaged across runs)

| `azure_iot_operations_mqtt` | `azure_iot_operations_protocol` | Mean (ms) | Median (ms) | p99 (ms) | > 10 ms (%) | Between-run std of mean (ms) | Notes |
| --------------------------- | ------------------------------- | --------- | ----------- | -------- | ----------- | ---------------------------- | ----- |
| 1.1.1                       | 1.1.0                           | _TBD_     | _TBD_       | _TBD_    | _TBD_       | _TBD_                        | Post-2607 |
| 1.1.0                       | 1.0.1                           | _TBD_     | _TBD_       | _TBD_    | _TBD_       | _TBD_                        | 2607 Release |
| 1.0.2                       | 1.0.0                           | _TBD_     | _TBD_       | _TBD_    | _TBD_       | _TBD_                        | Pre-2607 |

### Per-run detail

| `azure_iot_operations_mqtt` | `azure_iot_operations_protocol` | Run | Mean (ms) | Median (ms) | p90 (ms) | p99 (ms) | Max (ms) | > 10 ms (%) | Std dev (ms) |
| --------------------------- | ------------------------------- | --- | --------- | ----------- | -------- | -------- | -------- | ----------- | ------------ |
| 1.1.1                       | 1.1.0                           | 1   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
|                             |                                 | 2   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
|                             |                                 | 3   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
| 1.1.0                       | 1.0.1                           | 1   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
|                             |                                 | 2   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
|                             |                                 | 3   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
| 1.0.2                       | 1.0.0                           | 1   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
|                             |                                 | 2   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |
|                             |                                 | 3   | _TBD_     | _TBD_       | _TBD_    | _TBD_    | _TBD_    | _TBD_       | _TBD_        |


> Environment: results depend on the host so only compare rows collected on the same machine/setup. Recommend using a non-burstable cloud VM for testing to avoid thermal throttling, background tasks, CPU boosts and other confounds.
>
> These results were from a Standard_F4s_v2 Azure VM with Ubuntu 22.04
