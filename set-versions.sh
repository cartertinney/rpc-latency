#!/usr/bin/env bash
# Pin the Azure IoT Operations SDK versions used by the workspace and update the lockfile.
#
# Updates the exact ("=x.y.z") pins in the workspace Cargo.toml for
# azure_iot_operations_mqtt and azure_iot_operations_protocol, then runs
# `cargo update --precise` so Cargo.lock resolves to exactly those versions.
#
# Usage:
#   ./set-versions.sh <mqtt-version> <protocol-version>
#
# Example:
#   ./set-versions.sh 1.1.0 1.0.1
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <mqtt-version> <protocol-version>" >&2
  echo "Example: $0 1.1.0 1.0.1" >&2
  exit 1
fi

MQTT_VERSION="$1"
PROTOCOL_VERSION="$2"

# Validate semver-ish input (x.y.z, optional pre-release/build suffix).
version_re='^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$'
for v in "$MQTT_VERSION" "$PROTOCOL_VERSION"; do
  if ! [[ "$v" =~ $version_re ]]; then
    echo "ERROR: '$v' is not a valid version (expected x.y.z)." >&2
    exit 1
  fi
done

# Operate from the workspace root (this script's directory).
cd "$(dirname "$0")"
if [ ! -f Cargo.toml ]; then
  echo "ERROR: Cargo.toml not found next to this script." >&2
  exit 1
fi

log() { echo "$(date +%T) $*"; }

log "Pinning azure_iot_operations_mqtt = \"=$MQTT_VERSION\" and azure_iot_operations_protocol = \"=$PROTOCOL_VERSION\" in Cargo.toml..."
sed -i -E \
  -e "s|^(azure_iot_operations_mqtt = \")=?[0-9][0-9A-Za-z.+-]*(\")|\1=$MQTT_VERSION\2|" \
  -e "s|^(azure_iot_operations_protocol = \")=?[0-9][0-9A-Za-z.+-]*(\")|\1=$PROTOCOL_VERSION\2|" \
  Cargo.toml

# Confirm both pins now match what we asked for.
if ! grep -q "azure_iot_operations_mqtt = \"=$MQTT_VERSION\"" Cargo.toml \
  || ! grep -q "azure_iot_operations_protocol = \"=$PROTOCOL_VERSION\"" Cargo.toml; then
  echo "ERROR: failed to update the version pins in Cargo.toml." >&2
  exit 1
fi

log "Updating Cargo.lock to the exact versions..."
cargo update -p azure_iot_operations_mqtt --precise "$MQTT_VERSION"
cargo update -p azure_iot_operations_protocol --precise "$PROTOCOL_VERSION"

log "Done. Now using mqtt $MQTT_VERSION and protocol $PROTOCOL_VERSION."
log "Build with: cargo build"
