#!/usr/bin/env bash
# Tear down the k3d cluster created by deploy-mq.sh.
#
# Deleting the k3d cluster removes everything in one shot: the k3s server node,
# the serverlb proxy, the MQ operator/broker pods, CRDs, and the published
# host port (1883). This is the fast, complete cleanup.
#
# Usage:
#   ./teardown-mq.sh [cluster-name]
#
# Env overrides (kept in sync with deploy-mq.sh):
#   CLUSTER_NAME   (default: mq-cluster — or pass as $1)
#   PRUNE_CHART    (default: 0 — set 1 to also `helm uninstall` before deleting
#                   the cluster; normally unnecessary since the cluster is deleted)
set -euo pipefail

CLUSTER_NAME="${1:-${CLUSTER_NAME:-mq-cluster}}"
PRUNE_CHART="${PRUNE_CHART:-0}"

log() { echo "$(date +%T) $*"; }

if ! command -v k3d >/dev/null 2>&1; then
  log "ERROR: k3d not found on PATH; nothing to clean up (or install k3d first)."
  exit 1
fi

if ! k3d cluster list --no-headers 2>/dev/null | grep -qw "$CLUSTER_NAME"; then
  log "No k3d cluster named '$CLUSTER_NAME' found. Nothing to do."
  exit 0
fi

if [ "$PRUNE_CHART" = "1" ] && command -v helm >/dev/null 2>&1; then
  log "Uninstalling the 'aio-broker' helm release (best effort)..."
  helm uninstall aio-broker >/dev/null 2>&1 || true
fi

log "Deleting k3d cluster '$CLUSTER_NAME'..."
k3d cluster delete "$CLUSTER_NAME"

log "Done. Cluster '$CLUSTER_NAME' removed."
