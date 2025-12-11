#!/bin/bash

# Kong Dataplane Node Deployment Script for GCP Cloud Run
# Deploys Kong Dataplane node to connect to Kong Konnect control plane
#
# Prerequisites:
#   - Kong cluster certificates must be placed in certs/ directory
#   - See certs/README.md for instructions on obtaining certificates from Kong Konnect
#   - Required files: certs/kong-cluster.crt and certs/kong-cluster-key.pem
#
# Usage: 
#   ./scripts/deploy-kong-dataplane.sh
#   GCP_PROJECT_ID=my-project ./scripts/deploy-kong-dataplane.sh
#   GCP_PROJECT_ID=my-project GCP_REGION=us-east1 ./scripts/deploy-kong-dataplane.sh

set -e  # Exit on any error

# Configuration - can be overridden via environment variables
PROJECT_ID=${GCP_PROJECT_ID:-"kong-hybrid-rate-limit-demo"}
REGION=${GCP_REGION:-"us-east1"}
SERVICE_NAME=${SERVICE_NAME:-"kong-dataplane"}

# Kong Konnect configuration (get these values from Konnect when you create a Data Plane Node)
# Required env vars:
#   KONG_CLUSTER_CONTROL_PLANE
#   KONG_CLUSTER_SERVER_NAME
#   KONG_CLUSTER_TELEMETRY_ENDPOINT
#   KONG_CLUSTER_TELEMETRY_SERVER_NAME
KONG_ROLE="data_plane"
KONG_DATABASE="off"
KONG_VITALS="off"
KONG_CLUSTER_MTLS="pki"
KONG_CLUSTER_CONTROL_PLANE=${KONG_CLUSTER_CONTROL_PLANE:-""}
KONG_CLUSTER_SERVER_NAME=${KONG_CLUSTER_SERVER_NAME:-""}
KONG_CLUSTER_TELEMETRY_ENDPOINT=${KONG_CLUSTER_TELEMETRY_ENDPOINT:-""}
KONG_CLUSTER_TELEMETRY_SERVER_NAME=${KONG_CLUSTER_TELEMETRY_SERVER_NAME:-""}
KONG_LUA_SSL_TRUSTED_CERTIFICATE="system"
KONG_KONNECT_MODE="on"

# Kong cluster certificates - loaded from files
# These certificates should be obtained from Kong Konnect and placed in the certs/ directory
# See certs/README.md for instructions
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERTS_DIR="$SCRIPT_DIR/../certs"

if [ ! -f "$CERTS_DIR/kong-cluster.crt" ]; then
    echo "Error: Kong cluster certificate not found at $CERTS_DIR/kong-cluster.crt"
    echo "Please see certs/README.md for instructions on obtaining certificates"
    exit 1
fi

if [ ! -f "$CERTS_DIR/kong-cluster-key.pem" ]; then
    echo "Error: Kong cluster private key not found at $CERTS_DIR/kong-cluster-key.pem"
    echo "Please see certs/README.md for instructions on obtaining certificates"
    exit 1
fi

KONG_CLUSTER_CERT=$(cat "$CERTS_DIR/kong-cluster.crt")
KONG_CLUSTER_CERT_KEY=$(cat "$CERTS_DIR/kong-cluster-key.pem")

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."

    # Check if gcloud is installed and authenticated
    if ! command -v gcloud &> /dev/null; then
        log_error "gcloud CLI is not installed. Please install it first."
        exit 1
    fi

    # Check if user is authenticated
    if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" | head -1 &> /dev/null; then
        log_error "Not authenticated with gcloud. Please run 'gcloud auth login'"
        exit 1
    fi

    # Set the project
    gcloud config set project $PROJECT_ID
    log_success "Prerequisites check passed"
}

validate_konnect_env() {
    if [ -z "$KONG_CLUSTER_CONTROL_PLANE" ] || [ -z "$KONG_CLUSTER_SERVER_NAME" ] || [ -z "$KONG_CLUSTER_TELEMETRY_ENDPOINT" ] || [ -z "$KONG_CLUSTER_TELEMETRY_SERVER_NAME" ]; then
        log_error "Missing required Konnect hybrid variables."
        echo ""
        echo "Set these environment variables (copy/paste from Konnect's Data Plane Node config):"
        echo "  export KONG_CLUSTER_CONTROL_PLANE='xxxx.us.cp0.konghq.com:443'"
        echo "  export KONG_CLUSTER_SERVER_NAME='xxxx.us.cp0.konghq.com'"
        echo "  export KONG_CLUSTER_TELEMETRY_ENDPOINT='xxxx.us.tp0.konghq.com:443'"
        echo "  export KONG_CLUSTER_TELEMETRY_SERVER_NAME='xxxx.us.tp0.konghq.com'"
        echo ""
        exit 1
    fi
}

# Deploy Kong Dataplane to Cloud Run
deploy_dataplane() {
    log_info "Deploying Kong Dataplane node to Cloud Run..."
    
    # Check if service already exists
    EXISTING_SERVICE=$(gcloud run services describe $SERVICE_NAME --region=$REGION --format="value(status.url)" 2>/dev/null || echo "")
    
    if [ -n "$EXISTING_SERVICE" ]; then
        log_warning "Kong Dataplane service already exists: $EXISTING_SERVICE"
        read -p "Do you want to update it? (y/N): " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            log_info "Keeping existing service"
            return
        fi
    fi

    # Deploy Kong Dataplane using the official Kong Gateway image
    gcloud run deploy $SERVICE_NAME \
        --image=kong/kong-gateway:3.11 \
        --platform=managed \
        --region=$REGION \
        --allow-unauthenticated \
        --memory=1Gi \
        --cpu=1000m \
        --max-instances=10 \
        --min-instances=1 \
        --timeout=300s \
        --port=8000 \
        --set-env-vars="KONG_ROLE=$KONG_ROLE,KONG_DATABASE=$KONG_DATABASE,KONG_VITALS=$KONG_VITALS,KONG_CLUSTER_MTLS=$KONG_CLUSTER_MTLS,KONG_CLUSTER_CONTROL_PLANE=$KONG_CLUSTER_CONTROL_PLANE,KONG_CLUSTER_SERVER_NAME=$KONG_CLUSTER_SERVER_NAME,KONG_CLUSTER_TELEMETRY_ENDPOINT=$KONG_CLUSTER_TELEMETRY_ENDPOINT,KONG_CLUSTER_TELEMETRY_SERVER_NAME=$KONG_CLUSTER_TELEMETRY_SERVER_NAME,KONG_LUA_SSL_TRUSTED_CERTIFICATE=$KONG_LUA_SSL_TRUSTED_CERTIFICATE,KONG_KONNECT_MODE=$KONG_KONNECT_MODE" \
        --set-secrets="KONG_CLUSTER_CERT=kong-cluster-cert:latest,KONG_CLUSTER_CERT_KEY=kong-cluster-cert-key:latest" \
        --quiet

    log_success "Kong Dataplane deployed to Cloud Run"
}

# Create secrets for certificates
create_secrets() {
    log_info "Creating secrets for Kong cluster certificates..."
    
    # Create cluster certificate secret
    if gcloud secrets describe kong-cluster-cert --quiet 2>/dev/null; then
        log_info "Secret kong-cluster-cert already exists, updating..."
        echo "$KONG_CLUSTER_CERT" | gcloud secrets versions add kong-cluster-cert \
            --data-file=- \
            --quiet
    else
        log_info "Creating new secret kong-cluster-cert..."
        echo "$KONG_CLUSTER_CERT" | gcloud secrets create kong-cluster-cert \
            --data-file=- \
            --replication-policy="user-managed" \
            --locations=$REGION \
            --quiet
    fi
    
    # Create cluster certificate key secret
    if gcloud secrets describe kong-cluster-cert-key --quiet 2>/dev/null; then
        log_info "Secret kong-cluster-cert-key already exists, updating..."
        echo "$KONG_CLUSTER_CERT_KEY" | gcloud secrets versions add kong-cluster-cert-key \
            --data-file=- \
            --quiet
    else
        log_info "Creating new secret kong-cluster-cert-key..."
        echo "$KONG_CLUSTER_CERT_KEY" | gcloud secrets create kong-cluster-cert-key \
            --data-file=- \
            --replication-policy="user-managed" \
            --locations=$REGION \
            --quiet
    fi
    
    log_success "Secrets created successfully"
}

# Test the dataplane connection
test_dataplane() {
    log_info "Testing Kong Dataplane connection..."
    
    # Get the service URL
    SERVICE_URL=$(gcloud run services describe $SERVICE_NAME --region=$REGION --format="value(status.url)")
    
    if [ -z "$SERVICE_URL" ]; then
        log_error "Failed to get service URL"
        return 1
    fi
    
    log_info "Dataplane URL: $SERVICE_URL"
    
    # Wait for the service to be ready
    log_info "Waiting for service to be ready..."
    sleep 30
    
    # Test basic connectivity
    if curl -s -f "${SERVICE_URL}/" > /dev/null; then
        log_success "Kong Dataplane is responding"
    else
        log_warning "Kong Dataplane may still be starting up or has connectivity issues"
        log_info "Check the service logs: gcloud run services logs read $SERVICE_NAME --region=$REGION"
    fi
    
    # Test with a simple request
    log_info "Testing proxy functionality..."
    TEST_RESPONSE=$(curl -s -w "%{http_code}" -o /dev/null "${SERVICE_URL}/" || echo "000")
    
    if [ "$TEST_RESPONSE" = "404" ] || [ "$TEST_RESPONSE" = "200" ]; then
        log_success "Kong Dataplane proxy is working (HTTP $TEST_RESPONSE)"
    else
        log_warning "Unexpected response code: $TEST_RESPONSE"
    fi
}

# Show connection status
show_status() {
    log_info "Kong Dataplane Status:"
    echo "========================"
    
    SERVICE_URL=$(gcloud run services describe $SERVICE_NAME --region=$REGION --format="value(status.url)" 2>/dev/null || echo "Not deployed")
    
    if [ "$SERVICE_URL" != "Not deployed" ]; then
        log_success "Dataplane URL: $SERVICE_URL"
        log_info "Control Plane: $KONG_CLUSTER_CONTROL_PLANE"
        log_info "Telemetry: $KONG_CLUSTER_TELEMETRY_ENDPOINT"
        log_info "Mode: Hybrid (Konnect)"
        echo ""
        log_info "Verify dataplane is running:"
        log_info "  curl $SERVICE_URL/"
        echo ""
        log_info "Expected: {\"message\":\"no Route matched with those values\"}"
        log_info "This is CORRECT! Routes are not configured yet."
        echo ""
        log_info "Check logs if needed:"
        log_info "  gcloud run services logs read $SERVICE_NAME --region=$REGION"
    else
        log_error "Dataplane not deployed"
    fi
}

# Main function
main() {
    echo "Kong Dataplane Deployment"
    echo "============================"
    echo ""
    log_info "Project: $PROJECT_ID"
    log_info "Region: $REGION"
    log_info "Service: $SERVICE_NAME"
    echo ""
    
    check_prerequisites
    validate_konnect_env
    create_secrets
    deploy_dataplane
    test_dataplane
    show_status
    
    echo ""
    log_success "Kong Dataplane deployment complete."
    echo ""
    log_info "Next Steps:"
    log_info "1. Wait 2-3 minutes for dataplane to connect to Kong Konnect"
    log_info "2. Verify connection at: https://cloud.konghq.com/us/gateway-manager"
    log_info "3. Configure Kong Gateway (creates routes, API keys, rate limiting):"
    log_info "   ./scripts/setup-kong.sh --token YOUR_KONNECT_TOKEN"
    log_info ""
    log_info "After Step 3, test with API keys:"
    log_info "  curl -H \"X-API-Key: free-trial-key\" \$DATAPLANE_URL/api/hello"
}

# Run main function
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi
