# Latency Results

Round-trip latency for the `poke` RPC command over **10,000 pokes** (warm-up excluded),
compared across Azure IoT Operations SDK dependency versions.

## How to reproduce

1. Deploy the broker: `./deploy-mq.sh`
2. Run 10,000 pokes: `./run_test.sh 10000` (builds release, runs executor +
   invoker, stops the executor when done).
3. Record the stats (mean / median / p99 / variance / std dev) from the invoker's
   end-of-run output.

To test a different version pair, use the helper script to update both the
[`Cargo.toml`](Cargo.toml) pins and the lockfile:

```bash
./set-versions.sh <mqtt-version> <protocol-version>   # e.g. 1.1.0 1.0.1
```

## Results

| `azure_iot_operations_mqtt` | `azure_iot_operations_protocol` | Mean (ms) | Median (ms) | p99 (ms) | Variance (ms²) | Std dev (ms) | Notes |
| --------------------------- | ------------------------------- | --------- | ----------- | -------- | -------------- | ------------ | ----- |
| 1.1.1                       | 1.1.0                           | _TBD_     | _TBD_       | _TBD_    | _TBD_          | _TBD_        | Post-2607 |
| 1.1.0                       | 1.0.1                           | _TBD_     | _TBD_       | _TBD_    | _TBD_          | _TBD_        | 2607 Release |
| 1.0.2                       | 1.0.0                           | _TBD_     | _TBD_       | _TBD_    | _TBD_          | _TBD_        | Pre-2607 |


> Environment: results depend on the host so only compare rows collected on the same machine/setup. Recommend using a non-burstable cloud VM for testing to avoid thermal throttling, background tasks, and CPU boosts and other confounds.
>
> These results were from a Standard_F4s_v2 Azure VM with Ubuntu 22.04
