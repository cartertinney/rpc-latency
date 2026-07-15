#!/usr/bin/env bash
# Deploy the AIO MQ broker on a fresh k3d cluster.
#
# This reuses the Azure-NBC CI approach for standing up MQ on k3d
# (https://msazure.visualstudio.com/One/_git/Azure-NBC, ci/e2e/scripts/deploy_mq.sh):
# it pulls the `aio-broker` helm chart from the public build ACR and applies the
# chart's "simple" example (port 1883, no auth, no TLS, no internal encryption).
#
# Usage:
#   ./deploy-mq.sh [cluster-name]
#
# Env overrides:
#   MQ_IMAGE_ACR      (default: mqbuilds.azurecr.io)
#   MQ_IMAGE_VERSION  (default: 1.6.0)
#   RECREATE_CLUSTER  (default: 1 — delete + recreate the cluster first)
set -euo pipefail

CLUSTER_NAME="${1:-mq-cluster}"
MQ_IMAGE_ACR="${MQ_IMAGE_ACR:-mqbuilds.azurecr.io}"
MQ_IMAGE_VERSION="${MQ_IMAGE_VERSION:-1.6.0}"
RECREATE_CLUSTER="${RECREATE_CLUSTER:-1}"

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

log() { echo "$(date +%T) $*"; }

if [ "$RECREATE_CLUSTER" = "1" ]; then
  log "Deleting any existing k3d cluster '$CLUSTER_NAME'..."
  k3d cluster delete "$CLUSTER_NAME" >/dev/null 2>&1 || true

  log "Creating fresh k3d cluster '$CLUSTER_NAME' (host 1883 -> broker)..."
  # Publish the broker port so nothing depends on the (changeable) node Docker IP:
  #   1883  -> broker (optional local MQTT testing)
  k3d cluster create "$CLUSTER_NAME" \
    -p "1883:1883@server:0" \
    --k3s-arg "--kubelet-arg=container-log-max-size=100Mi@server:*" \
    --k3s-arg "--kubelet-arg=container-log-max-files=10@server:*"

  log "Waiting for the Kubernetes API to be ready..."
  kubectl wait --for=condition=Ready nodes --all --timeout=120s
fi

log "Pulling aio-broker chart oci://$MQ_IMAGE_ACR/helm/aio-broker:$MQ_IMAGE_VERSION ..."
( cd "$WORKDIR" && helm pull "oci://$MQ_IMAGE_ACR/helm/aio-broker" --version "$MQ_IMAGE_VERSION" --untar )

log "Installing the broker operator (helm release 'aio-broker')..."
helm install aio-broker "$WORKDIR/aio-broker" --wait --timeout 5m \
  --set image.containerRegistry="$MQ_IMAGE_ACR"

log "Waiting for MQ CRDs..."
for _ in $(seq 1 12); do
  if kubectl get crd brokers.mqttbroker.iotoperations.azure.com >/dev/null 2>&1; then
    break
  fi
  sleep 5
done

log "Applying the 'simple' broker deployment (port 1883, no auth, no TLS)..."
kubectl apply -f "$WORKDIR/aio-broker/examples/deployment.simple.yaml"

log "Exposing the broker on the node via a LoadBalancer service (so host port 1883 reaches it)..."
# The simple deployment's BrokerListener creates a ClusterIP service named 'aio-broker',
# which is NOT reachable on the k3d node's port 1883 (ClusterIP is cluster-internal only),
# so the k3d host mapping 1883:1883 would accept connections then drop them (UnexpectedEof).
# Switch the listener to a LoadBalancer service: k3s ServiceLB (klipper) then binds node
# port 1883 and forwards to the broker, so host localhost:1883 reaches it.
for _ in $(seq 1 12); do
  listener_name="$(kubectl get brokerlistener -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
  if [ -n "$listener_name" ]; then
    break
  fi
  sleep 5
done
kubectl patch brokerlistener "${listener_name:-listener}" --type merge \
  -p '{"spec":{"serviceType":"LoadBalancer"}}'

log "Waiting for the Broker to reach Running..."
for _ in $(seq 1 24); do
  status="$(kubectl get broker -o custom-columns=':status.runtimeStatus.status' --no-headers 2>/dev/null || true)"
  log "Broker status: ${status:-<none>}"
  if [[ "$status" == *Running* ]]; then
    log "Broker is ready."
    kubectl get pods
    exit 0
  fi
  sleep 10
done

log "ERROR: broker did not reach Running in time"
kubectl get pods
kubectl get broker -o wide || true
exit 1
