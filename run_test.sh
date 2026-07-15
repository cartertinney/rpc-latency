#!/usr/bin/env bash
# Compile and run the executor + invoker together for one latency test run.
#
# Starts the executor in the background, runs the invoker in the foreground, and
# automatically stops the executor when the invoker finishes (or on Ctrl-C) — so
# there's no need to juggle two terminals.
#
# Builds in release mode (the meaningful profile for latency measurement).
# The MQ broker must already be deployed (see ./deploy-mq.sh) and reachable on
# localhost:1883.
#
# Usage:
#   ./run_test.sh [poke-count]
#     poke-count : optional; passed to the invoker (default: run indefinitely)
#
# Examples:
#   ./run_test.sh 10000     # 10,000 pokes, then both shut down
#   ./run_test.sh           # run until Ctrl-C
set -euo pipefail

POKE_COUNT="${1:-}"

log() { echo "$(date +%T) $*"; }

# Resolve the build output directory (honours CARGO_TARGET_DIR if set).
TARGET_DIR="${CARGO_TARGET_DIR:-target}"
EXECUTOR_BIN="$TARGET_DIR/release/executor"
INVOKER_BIN="$TARGET_DIR/release/invoker"

# Build both up front so the executor is ready to run immediately.
log "Building executor and invoker (release)..."
cargo build --release -p executor -p invoker

if [ ! -x "$EXECUTOR_BIN" ] || [ ! -x "$INVOKER_BIN" ]; then
  log "ERROR: built binaries not found under '$TARGET_DIR/release/'."
  exit 1
fi

# Start the executor in the background.
log "Starting executor..."
"$EXECUTOR_BIN" &
EXECUTOR_PID=$!

# Always stop the executor on exit (normal completion, error, or Ctrl-C).
cleanup() {
  if kill -0 "$EXECUTOR_PID" 2>/dev/null; then
    log "Stopping executor (pid $EXECUTOR_PID)..."
    kill "$EXECUTOR_PID" 2>/dev/null || true
    wait "$EXECUTOR_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

# Give the executor a moment to connect and subscribe before invoking.
sleep 2

# Run the invoker in the foreground; blocks until it finishes.
log "Starting invoker..."
if [ -n "$POKE_COUNT" ]; then
  "$INVOKER_BIN" "$POKE_COUNT"
else
  "$INVOKER_BIN"
fi

log "Invoker finished; executor will be stopped."
