#!/bin/bash
#
# Create (or reuse) a Kong Konnect Hybrid control plane.
#
# This script is intentionally simple + idempotent:
# - If a control plane with the given name exists, it prints the ID and exits 0
# - Otherwise it creates one via Konnect API and prints the new ID
#
# Usage:
#   ./scripts/create-konnect-control-plane.sh --token kpat_... [--region us|eu|au] [--name NAME]
#
# Or:
#   KONNECT_TOKEN=kpat_... KONNECT_REGION=us CONTROL_PLANE_NAME=kong-hybrid-rate-limit-demo ./scripts/create-konnect-control-plane.sh
#
# Notes:
# - DO NOT hardcode tokens in files.
# - After creating the control plane, you still need to generate data plane certificates in Konnect
#   (Gateway Manager → Control plane → Data plane nodes → Generate certificate).
#

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

show_usage() {
  cat <<'EOF'
Create a Kong Konnect control plane (idempotent).

Usage:
  create-konnect-control-plane.sh --token kpat_... [--region us|eu|au] [--name NAME]

Environment variables (optional):
  KONNECT_TOKEN
  KONNECT_REGION        (default: us)
  CONTROL_PLANE_NAME    (default: kong-hybrid-rate-limit-demo)

Examples:
  ./scripts/create-konnect-control-plane.sh --token kpat_... --region us --name kong-hybrid-rate-limit-demo
  KONNECT_TOKEN=kpat_... ./scripts/create-konnect-control-plane.sh
EOF
}

KONNECT_TOKEN="${KONNECT_TOKEN:-""}"
KONNECT_REGION="${KONNECT_REGION:-"us"}"
CONTROL_PLANE_NAME="${CONTROL_PLANE_NAME:-"kong-hybrid-rate-limit-demo"}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --token)
      KONNECT_TOKEN="$2"; shift 2 ;;
    --region)
      KONNECT_REGION="$2"; shift 2 ;;
    --name)
      CONTROL_PLANE_NAME="$2"; shift 2 ;;
    --help|-h)
      show_usage; exit 0 ;;
    *)
      log_error "Unknown argument: $1"
      show_usage
      exit 1
      ;;
  esac
done

if [[ -z "$KONNECT_TOKEN" ]]; then
  log_error "KONNECT_TOKEN is required."
  show_usage
  exit 1
fi

if [[ ! "$KONNECT_TOKEN" =~ ^kpat_ ]]; then
  log_error "Token format looks wrong (expected to start with 'kpat_')."
  exit 1
fi

case "$KONNECT_REGION" in
  us) KONNECT_API_BASE="https://us.api.konghq.com" ;;
  eu) KONNECT_API_BASE="https://eu.api.konghq.com" ;;
  au) KONNECT_API_BASE="https://au.api.konghq.com" ;;
  *)
    log_error "Invalid region: $KONNECT_REGION (expected us|eu|au)"
    exit 1
    ;;
esac

if ! command -v jq >/dev/null 2>&1; then
  log_error "jq is required. Install jq and re-run."
  exit 1
fi

log_info "Using Konnect region: $KONNECT_REGION"
log_info "Target control plane name: $CONTROL_PLANE_NAME"

# 1) Find existing control plane by name
EXISTING_ID="$(curl -sS -H "Authorization: Bearer $KONNECT_TOKEN" \
  "$KONNECT_API_BASE/v2/control-planes" | \
  jq -r ".data[] | select(.name == \"$CONTROL_PLANE_NAME\") | .id" | head -n 1)"

if [[ -n "${EXISTING_ID:-}" && "${EXISTING_ID:-}" != "null" ]]; then
  log_success "Control plane already exists."
  echo "$EXISTING_ID"
  exit 0
fi

log_info "Creating control plane via Konnect API..."

# 2) Create control plane
#
# Konnect's control plane schema can evolve; we keep the request minimal.
# If your Konnect org requires additional fields, the API will respond with a validation error.
CREATE_RESP="$(curl -sS -X POST \
  -H "Authorization: Bearer $KONNECT_TOKEN" \
  -H "Content-Type: application/json" \
  "$KONNECT_API_BASE/v2/control-planes" \
  -d "{\"name\":\"$CONTROL_PLANE_NAME\"}")"

NEW_ID="$(echo "$CREATE_RESP" | jq -r '.id // empty')"
if [[ -z "$NEW_ID" ]]; then
  log_error "Failed to create control plane."
  echo "$CREATE_RESP" | jq . 2>/dev/null || echo "$CREATE_RESP"
  exit 1
fi

log_success "Created control plane."
echo "$NEW_ID"


