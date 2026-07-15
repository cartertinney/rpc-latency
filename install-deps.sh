#!/usr/bin/env bash
# Install all dependencies required to run the rpc-latency POC on a fresh Linux VM.
#
# Installs (idempotently — skips anything already present):
#   - Docker Engine (native Linux; NOT Docker Desktop)
#   - k3d, kubectl, helm
#   - Rust toolchain (via rustup)
#
# Target: Debian/Ubuntu (apt-based), the common Azure/AWS Linux image family.
# Run as a normal user with sudo available (system packages need root; rustup is
# installed for the invoking user).
#
# Usage:
#   ./install-deps.sh
set -euo pipefail

log() { echo "$(date +%T) $*"; }

# --- Preconditions ---------------------------------------------------------
if ! command -v apt-get >/dev/null 2>&1; then
  log "ERROR: this script targets Debian/Ubuntu (apt-get not found)."
  log "Install Docker, k3d, kubectl, helm, and Rust manually for your distro."
  exit 1
fi

if [ "$(id -u)" -eq 0 ]; then
  SUDO=""
else
  if ! command -v sudo >/dev/null 2>&1; then
    log "ERROR: not root and 'sudo' is not available."
    exit 1
  fi
  SUDO="sudo"
fi

# Map machine arch to the naming kubectl uses (k3d/helm/rustup auto-detect).
case "$(uname -m)" in
  x86_64) KARCH="amd64" ;;
  aarch64 | arm64) KARCH="arm64" ;;
  *)
    log "ERROR: unsupported architecture '$(uname -m)'."
    exit 1
    ;;
esac

# --- Base packages ---------------------------------------------------------
log "Updating apt and installing base packages (curl, ca-certificates)..."
$SUDO apt-get update -y
# build-essential (cc/linker), pkg-config + libssl-dev (for the openssl-sys
# dependency of azure_iot_operations_mqtt), git, and curl/certs.
$SUDO apt-get install -y curl ca-certificates git build-essential pkg-config libssl-dev

# --- Docker Engine ---------------------------------------------------------
if command -v docker >/dev/null 2>&1; then
  log "Docker already installed ($(docker --version 2>/dev/null || echo present)); skipping."
else
  log "Installing Docker Engine via get.docker.com..."
  curl -fsSL https://get.docker.com | $SUDO sh
  log "Enabling and starting the Docker service..."
  $SUDO systemctl enable --now docker || true
  if [ -n "$SUDO" ]; then
    log "Adding '$USER' to the 'docker' group (re-login required to take effect)..."
    $SUDO usermod -aG docker "$USER"
  fi
fi

# --- kubectl ---------------------------------------------------------------
if command -v kubectl >/dev/null 2>&1; then
  log "kubectl already installed; skipping."
else
  log "Installing kubectl (stable, $KARCH)..."
  kver="$(curl -L -s https://dl.k8s.io/release/stable.txt)"
  tmp="$(mktemp -d)"
  curl -L -o "$tmp/kubectl" "https://dl.k8s.io/release/${kver}/bin/linux/${KARCH}/kubectl"
  $SUDO install -o root -g root -m 0755 "$tmp/kubectl" /usr/local/bin/kubectl
  rm -rf "$tmp"
fi

# --- helm ------------------------------------------------------------------
if command -v helm >/dev/null 2>&1; then
  log "helm already installed; skipping."
else
  log "Installing helm v3 via get-helm-3..."
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | $SUDO bash
fi

# --- k3d -------------------------------------------------------------------
if command -v k3d >/dev/null 2>&1; then
  log "k3d already installed; skipping."
else
  log "Installing k3d..."
  curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | $SUDO bash
fi

# --- Rust ------------------------------------------------------------------
if command -v cargo >/dev/null 2>&1; then
  log "Rust toolchain already installed ($(rustc --version 2>/dev/null || echo present)); skipping."
else
  log "Installing Rust via rustup (stable)..."
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
fi

# --- Done ------------------------------------------------------------------
log "Dependency installation complete."
if [ -n "$SUDO" ]; then
  echo
  log "NOTE: log out and back in (or run 'newgrp docker') so the docker group applies."
  log "NOTE: run 'source \$HOME/.cargo/env' or open a new shell to get cargo on PATH."
fi
log "Then verify everything with: ./prereq-check.sh"
