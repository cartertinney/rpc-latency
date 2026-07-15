#!/usr/bin/env bash
# Preflight checks for deploy-mq.sh.
#
# Validates that a Linux (incl. WSL2) environment has everything required to
# run the mRPC latency test, including:
#   - required CLIs: k3d, kubectl, helm (v3.8+ for OCI), docker
#   - a reachable Docker daemon
#   - host port 1883 is free
#   - (optional) the aio-broker chart can be pulled from the ACR
#
# Usage:
#   ./prereq-check.sh
#
# Env overrides (kept in sync with deploy-mq.sh):
#   MQ_IMAGE_ACR      (default: mqbuilds.azurecr.io)
#   MQ_IMAGE_VERSION  (default: 1.6.0)
#   CHECK_ACR         (default: 1 — set 0 to skip the network pull test)
#   REQUIRED_PORTS    (default: "1883")
set -uo pipefail

MQ_IMAGE_ACR="${MQ_IMAGE_ACR:-mqbuilds.azurecr.io}"
MQ_IMAGE_VERSION="${MQ_IMAGE_VERSION:-1.6.0}"
CHECK_ACR="${CHECK_ACR:-1}"
REQUIRED_PORTS="${REQUIRED_PORTS:-1883}"

# Minimum Helm version required for OCI (oci://) chart support.
HELM_MIN_MAJOR=3
HELM_MIN_MINOR=8

# Minimum Rust version required by the azure_iot_operations_* crates.
RUST_MIN_MAJOR=1
RUST_MIN_MINOR=88

failures=0
warnings=0

if [ -t 1 ]; then
  RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; BOLD=$'\033[1m'; RESET=$'\033[0m'
else
  RED=""; GREEN=""; YELLOW=""; BOLD=""; RESET=""
fi

pass() { echo "  ${GREEN}[PASS]${RESET} $*"; }
warn() { echo "  ${YELLOW}[WARN]${RESET} $*"; warnings=$((warnings + 1)); }
fail() { echo "  ${RED}[FAIL]${RESET} $*"; failures=$((failures + 1)); }
section() { echo; echo "${BOLD}$*${RESET}"; }

# --- CLI tools -------------------------------------------------------------
section "Required CLI tools"
for tool in k3d kubectl helm docker cargo rustc; do
  if command -v "$tool" >/dev/null 2>&1; then
    pass "$tool found at $(command -v "$tool")"
  else
    fail "$tool not found on PATH"
  fi
done

# --- Helm version ----------------------------------------------------------
section "Helm version (OCI support needs v${HELM_MIN_MAJOR}.${HELM_MIN_MINOR}+)"
if command -v helm >/dev/null 2>&1; then
  helm_ver="$(helm version --template '{{.Version}}' 2>/dev/null || true)"
  helm_ver="${helm_ver#v}"
  if [ -n "$helm_ver" ]; then
    helm_major="${helm_ver%%.*}"
    helm_rest="${helm_ver#*.}"
    helm_minor="${helm_rest%%.*}"
    if [ "${helm_major:-0}" -gt "$HELM_MIN_MAJOR" ] 2>/dev/null || \
       { [ "${helm_major:-0}" -eq "$HELM_MIN_MAJOR" ] && [ "${helm_minor:-0}" -ge "$HELM_MIN_MINOR" ]; } 2>/dev/null; then
      pass "helm v$helm_ver supports OCI registries"
    else
      fail "helm v$helm_ver is too old; need v${HELM_MIN_MAJOR}.${HELM_MIN_MINOR}+ for oci:// charts"
    fi
  else
    warn "could not determine helm version"
  fi
else
  fail "helm not installed (see above)"
fi

# --- Rust version ----------------------------------------------------------
section "Rust version (crates need v${RUST_MIN_MAJOR}.${RUST_MIN_MINOR}+)"
if command -v rustc >/dev/null 2>&1; then
  # e.g. "rustc 1.90.0 (1159e78c4 2025-09-14)" -> "1.90.0"
  rust_ver="$(rustc --version 2>/dev/null | awk '{print $2}')"
  if [ -n "$rust_ver" ]; then
    rust_major="${rust_ver%%.*}"
    rust_rest="${rust_ver#*.}"
    rust_minor="${rust_rest%%.*}"
    if [ "${rust_major:-0}" -gt "$RUST_MIN_MAJOR" ] 2>/dev/null || \
       { [ "${rust_major:-0}" -eq "$RUST_MIN_MAJOR" ] && [ "${rust_minor:-0}" -ge "$RUST_MIN_MINOR" ]; } 2>/dev/null; then
      pass "rustc v$rust_ver meets the minimum"
    else
      fail "rustc v$rust_ver is too old; need v${RUST_MIN_MAJOR}.${RUST_MIN_MINOR}+ (try 'rustup update')"
    fi
  else
    warn "could not determine rustc version"
  fi
else
  fail "rustc not installed (install via https://rustup.rs)"
fi

# --- Docker daemon ---------------------------------------------------------
section "Docker daemon"
is_wsl() { grep -qiE "microsoft|wsl" /proc/version 2>/dev/null; }

if command -v docker >/dev/null 2>&1; then
  if docker info >/dev/null 2>&1; then
    pass "Docker daemon is reachable"
  else
    fail "cannot reach the Docker daemon (is it running?)"
    if is_wsl; then
      warn "On WSL: ensure Docker Desktop is running on Windows with WSL integration enabled for this distro (Settings -> Resources -> WSL Integration), and that Resource Saver hasn't paused the engine (Settings -> Resources -> Advanced)"
    fi
  fi
else
  fail "docker not installed (see above)"
fi

# --- Host ports ------------------------------------------------------------
section "Host port availability (${REQUIRED_PORTS})"
port_checker=""
if command -v ss >/dev/null 2>&1; then
  port_checker="ss"
elif command -v netstat >/dev/null 2>&1; then
  port_checker="netstat"
fi

if [ -z "$port_checker" ]; then
  warn "neither 'ss' nor 'netstat' available; skipping port checks"
else
  for port in $REQUIRED_PORTS; do
    if [ "$port_checker" = "ss" ]; then
      listening="$(ss -ltn "( sport = :$port )" 2>/dev/null | grep -c ":$port ")"
    else
      listening="$(netstat -ltn 2>/dev/null | grep -c ":$port ")"
    fi
    if [ "${listening:-0}" -eq 0 ]; then
      pass "port $port is free"
    else
      fail "port $port is already in use (k3d cluster create will fail to publish it)"
    fi
  done
fi

# --- ACR reachability (optional) -------------------------------------------
section "ACR chart pull ($MQ_IMAGE_ACR)"
if [ "$CHECK_ACR" != "1" ]; then
  warn "skipped (CHECK_ACR=$CHECK_ACR)"
elif ! command -v helm >/dev/null 2>&1; then
  warn "skipped (helm not installed)"
else
  acr_tmp="$(mktemp -d)"
  if helm pull "oci://$MQ_IMAGE_ACR/helm/aio-broker" --version "$MQ_IMAGE_VERSION" \
       --untar -d "$acr_tmp" >/dev/null 2>&1; then
    pass "pulled aio-broker chart v$MQ_IMAGE_VERSION from $MQ_IMAGE_ACR"
  else
    fail "could not pull chart from $MQ_IMAGE_ACR (auth needed? try 'az acr login -n ${MQ_IMAGE_ACR%%.*}' or check network access)"
  fi
  rm -rf "$acr_tmp"
fi

# --- Summary ---------------------------------------------------------------
section "Summary"
if [ "$failures" -eq 0 ]; then
  if [ "$warnings" -eq 0 ]; then
    echo "  ${GREEN}All checks passed. You are ready to run ./deploy-mq.sh${RESET}"
  else
    echo "  ${GREEN}All required checks passed${RESET} (${YELLOW}$warnings warning(s)${RESET}). You should be able to run ./deploy-mq.sh"
  fi
  exit 0
else
  echo "  ${RED}$failures check(s) failed${RESET} (${YELLOW}$warnings warning(s)${RESET}). Resolve the failures above before running ./deploy-mq.sh"
  exit 1
fi
