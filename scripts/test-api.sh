#!/bin/bash
#
# Test script for Kong Rate Limiting Demo
# Tests both API keys and demonstrates rate limiting
#
# Usage:
#   ./scripts/test-api.sh
#   ./scripts/test-api.sh --url https://your-dataplane-url.run.app
#

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Configuration
GCP_REGION=${GCP_REGION:-"us-east1"}
DATAPLANE_URL=""

# Parse arguments
while [[ $# -gt 0 ]]; do
  case "$1" in
    --url)
      DATAPLANE_URL="$2"; shift 2 ;;
    --help|-h)
      echo "Usage: $0 [--url DATAPLANE_URL]"
      echo ""
      echo "If --url is not provided, auto-detects from Cloud Run."
      exit 0
      ;;
    *)
      echo "Unknown argument: $1"
      exit 1
      ;;
  esac
done

# Auto-detect dataplane URL if not provided
if [[ -z "$DATAPLANE_URL" ]]; then
  echo -e "${BLUE}[INFO]${NC} Auto-detecting Kong Dataplane URL..."
  DATAPLANE_URL=$(gcloud run services describe kong-dataplane --region=$GCP_REGION --format="value(status.url)" 2>/dev/null || true)
  
  if [[ -z "$DATAPLANE_URL" ]]; then
    echo -e "${RED}[ERROR]${NC} Could not detect dataplane URL. Please provide --url"
    exit 1
  fi
fi

echo ""
echo -e "${CYAN}╔════════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║          Kong Rate Limiting Demo - Test Suite              ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BLUE}Dataplane URL:${NC} $DATAPLANE_URL"
echo ""

# Test function
test_endpoint() {
  local key=$1
  local endpoint=$2
  local expected_status=$3
  local description=$4
  
  local status=$(curl -s -o /dev/null -w "%{http_code}" -H "X-API-Key: $key" "$DATAPLANE_URL$endpoint")
  
  if [[ "$status" == "$expected_status" ]]; then
    echo -e "  ${GREEN}✓${NC} $description (HTTP $status)"
    return 0
  else
    echo -e "  ${RED}✗${NC} $description - Expected $expected_status, got $status"
    return 1
  fi
}

# ============================================
# Test 1: Basic Connectivity
# ============================================
echo -e "${YELLOW}━━━ Test 1: Basic Connectivity ━━━${NC}"
echo ""

echo -e "${BLUE}Testing free-trial-key:${NC}"
test_endpoint "free-trial-key" "/api/health" "200" "Health endpoint"
test_endpoint "free-trial-key" "/api/hello" "200" "Hello endpoint"
test_endpoint "free-trial-key" "/api/whoami" "200" "Whoami endpoint"

echo ""
echo -e "${BLUE}Testing pro-key:${NC}"
test_endpoint "pro-key" "/api/health" "200" "Health endpoint"
test_endpoint "pro-key" "/api/hello" "200" "Hello endpoint"
test_endpoint "pro-key" "/api/whoami" "200" "Whoami endpoint"

echo ""

# ============================================
# Test 2: Consumer Identity
# ============================================
echo -e "${YELLOW}━━━ Test 2: Consumer Identity ━━━${NC}"
echo ""

echo -e "${BLUE}free-trial-key consumer info:${NC}"
curl -s -H "X-API-Key: free-trial-key" "$DATAPLANE_URL/api/whoami" | jq -r '"  Consumer: \(.consumer.username) (\(.consumer.custom_id))"'

echo ""
echo -e "${BLUE}pro-key consumer info:${NC}"
curl -s -H "X-API-Key: pro-key" "$DATAPLANE_URL/api/whoami" | jq -r '"  Consumer: \(.consumer.username) (\(.consumer.custom_id))"'

echo ""

# ============================================
# Test 3: Rate Limiting - Free Trial (5/min)
# ============================================
echo -e "${YELLOW}━━━ Test 3: Rate Limiting - Free Trial (5 req/min) ━━━${NC}"
echo ""

echo -e "${BLUE}Sending 8 requests with free-trial-key:${NC}"
success_count=0
rate_limited_count=0

for i in {1..8}; do
  status=$(curl -s -o /dev/null -w "%{http_code}" -H "X-API-Key: free-trial-key" "$DATAPLANE_URL/api/hello")
  if [[ "$status" == "200" ]]; then
    echo -e "  Request $i: ${GREEN}$status (OK)${NC}"
    ((success_count++))
  elif [[ "$status" == "429" ]]; then
    echo -e "  Request $i: ${YELLOW}$status (Rate Limited)${NC}"
    ((rate_limited_count++))
  else
    echo -e "  Request $i: ${RED}$status (Unexpected)${NC}"
  fi
done

echo ""
echo -e "  Summary: ${GREEN}$success_count passed${NC}, ${YELLOW}$rate_limited_count rate limited${NC}"

if [[ $rate_limited_count -gt 0 ]]; then
  echo -e "  ${GREEN}✓${NC} Rate limiting is working!"
else
  echo -e "  ${YELLOW}⚠${NC} Rate limiting may not have kicked in yet (wait a moment and retry)"
fi

echo ""

# ============================================
# Test 4: Rate Limiting - Pro (60/min)
# ============================================
echo -e "${YELLOW}━━━ Test 4: Rate Limiting - Pro (60 req/min) ━━━${NC}"
echo ""

echo -e "${BLUE}Sending 10 requests with pro-key (should all pass):${NC}"
pro_success=0

for i in {1..10}; do
  status=$(curl -s -o /dev/null -w "%{http_code}" -H "X-API-Key: pro-key" "$DATAPLANE_URL/api/hello")
  if [[ "$status" == "200" ]]; then
    echo -e "  Request $i: ${GREEN}$status (OK)${NC}"
    ((pro_success++))
  else
    echo -e "  Request $i: ${RED}$status${NC}"
  fi
done

echo ""
if [[ $pro_success -eq 10 ]]; then
  echo -e "  ${GREEN}✓${NC} All 10 requests passed (Pro tier has higher limit)"
else
  echo -e "  ${YELLOW}⚠${NC} Some requests failed"
fi

echo ""

# ============================================
# Test 5: Invalid API Key
# ============================================
echo -e "${YELLOW}━━━ Test 5: Authentication ━━━${NC}"
echo ""

echo -e "${BLUE}Testing invalid API key:${NC}"
invalid_status=$(curl -s -o /dev/null -w "%{http_code}" -H "X-API-Key: invalid-key" "$DATAPLANE_URL/api/hello")
if [[ "$invalid_status" == "401" ]]; then
  echo -e "  ${GREEN}✓${NC} Invalid key rejected (HTTP 401)"
else
  echo -e "  ${RED}✗${NC} Expected 401, got $invalid_status"
fi

echo -e "${BLUE}Testing missing API key:${NC}"
missing_status=$(curl -s -o /dev/null -w "%{http_code}" "$DATAPLANE_URL/api/hello")
if [[ "$missing_status" == "401" ]]; then
  echo -e "  ${GREEN}✓${NC} Missing key rejected (HTTP 401)"
else
  echo -e "  ${RED}✗${NC} Expected 401, got $missing_status"
fi

echo ""

# ============================================
# Summary
# ============================================
echo -e "${CYAN}╔════════════════════════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║                    Test Complete                           ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════════════════════════╝${NC}"
echo ""
echo -e "${BLUE}API Keys for manual testing:${NC}"
echo "  free-trial-key  (5 req/min)   - tier_free_trial"
echo "  pro-key         (60 req/min)  - tier_pro"
echo ""
echo -e "${BLUE}Example commands:${NC}"
echo "  curl -H 'X-API-Key: free-trial-key' $DATAPLANE_URL/api/whoami"
echo "  curl -H 'X-API-Key: pro-key' $DATAPLANE_URL/api/hello"
echo ""

