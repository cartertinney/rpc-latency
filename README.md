# rpc-latency

A proof-of-concept for measuring RPC latency over MQTT, using the
[Azure IoT Operations SDKs](https://github.com/Azure/iot-operations-sdks) against
a locally-deployed Azure IoT Operations (AIO) MQ broker.

It consists of:

- **Shell tooling** to stand up (and tear down) the MQ broker on a local
  [k3d](https://k3d.io) cluster.
- **Two Rust binaries** — an `invoker` and an `executor` — that exchange an RPC
  command (`poke`) over the broker using the `azure_iot_operations_protocol` crate.

## Layout

```
deploy-mq.sh        # deploy the AIO MQ broker on a fresh k3d cluster
teardown-mq.sh      # delete the k3d cluster (full teardown)
prereq-check.sh     # validate the environment has everything required
Cargo.toml          # Rust workspace
common/             # shared RPC command definitions (topics, payloads)
invoker/            # invokes the 'poke' command and waits for response
executor/           # handles 'poke' requests: logs, then responds
```

## Prerequisites

- **Docker** (on WSL: Docker Desktop with WSL integration enabled for the distro)
- **k3d**, **kubectl**, **helm** (v3.8+ for OCI charts)
- **Rust** toolchain (v1.88+)
- Network/registry access to the MQ build ACR (`mqbuilds.azurecr.io`)

On a fresh Debian/Ubuntu VM you can install all of these at once:

```bash
./install-deps.sh
```

(Installs native Docker Engine, k3d, kubectl, helm, and Rust. Log out/in afterward
so the `docker` group applies.)


Run the checker to validate all of the above before you start:

```bash
./prereq-check.sh
```

It reports `[PASS]`/`[WARN]`/`[FAIL]` per check and exits non-zero if anything
required is missing. Useful env overrides:

| Variable           | Default               | Purpose                                   |
| ------------------ | --------------------- | ----------------------------------------- |
| `CHECK_ACR`        | `1`                   | Set `0` to skip the ACR chart-pull test   |
| `REQUIRED_PORTS`   | `1883`                | Space-separated host ports to check       |
| `MQ_IMAGE_ACR`     | `mqbuilds.azurecr.io` | Registry to pull the broker chart/images  |
| `MQ_IMAGE_VERSION` | `1.6.0`               | `aio-broker` chart version                |

## Deploy the MQ broker

```bash
./deploy-mq.sh [cluster-name]      # default cluster name: mq-cluster
```

This creates a fresh k3d cluster, installs the `aio-broker` operator, applies the
chart's "simple" broker (port `1883`, no auth, no TLS), and waits until the broker
reaches `Running`. Host port `1883` is published, so the broker is reachable at
`localhost:1883`.

Env overrides:

| Variable           | Default               | Purpose                                        |
| ------------------ | --------------------- | ---------------------------------------------- |
| `MQ_IMAGE_ACR`     | `mqbuilds.azurecr.io` | Registry to pull the broker chart/images       |
| `MQ_IMAGE_VERSION` | `1.6.0`               | `aio-broker` chart version                     |
| `RECREATE_CLUSTER` | `1`                   | Set `0` to reuse an existing cluster           |

> Note: `RECREATE_CLUSTER=1` deletes and recreates the named cluster on every run.

## Run the invoker and executor

The easiest way is the wrapper script, which builds both in release mode, starts
the executor, runs the invoker, and stops the executor automatically when the
invoker finishes (no terminal juggling):

```bash
./run_test.sh 10000   # 10,000 pokes, then both shut down
./run_test.sh         # run until Ctrl-C
```

Or run each binary manually in its own terminal:

```bash
cargo run -p executor         # subscribes and responds to 'poke' requests
cargo run -p invoker          # invokes 'poke' back-to-back, indefinitely
cargo run -p invoker -- 10000   # invokes 'poke' 10000 times, then exits
```

> For latency measurement use release builds (`run_test.sh` does this
> automatically); debug builds are significantly slower and noisier.

The invoker takes an optional positional argument for the number of pokes to send;
omit it to run indefinitely (Ctrl-C to stop). Pokes are sent back-to-back (no
inter-poke delay).

Expected output:

- **executor** logs `Received 'poke' command request` and `Sent response ...` for
  each invocation.
- **invoker** does one warm-up invoke (to establish the response subscription,
  logged separately), logs the `Round-trip time: X.XXX ms` for each poke, and
  prints mean / median / p99 / variance / std-dev stats at the end (on completion
  or Ctrl-C).

Both connect to `localhost:1883` (no auth, no TLS), matching the deployed broker.

### The `poke` command

The command contract is defined once in the [`common`](common/src/lib.rs) crate so
the invoker and executor cannot drift:

- Command name: `poke`
- Request topic: `rpc/poke/request`
- Response topic: `rpc/poke/response`
- Payloads: empty (`PokeRequestPayload` / `PokeResponsePayload`)

## Tear down

```bash
./teardown-mq.sh [cluster-name]        # deletes the k3d cluster and everything in it
```

Optional: `PRUNE_CHART=1 ./teardown-mq.sh` also runs `helm uninstall aio-broker` first
(normally unnecessary, since deleting the cluster removes everything).
