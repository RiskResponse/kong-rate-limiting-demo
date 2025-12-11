#!/bin/bash

# Go API and Kong Data Plane Deployment Script for Cloud Run
# Deploys both the improved Go API and Kong data plane for hybrid architecture
#
# Usage: 
#   ./scripts/deploy-app.sh
#   GCP_PROJECT_ID=my-project ./scripts/deploy-app.sh
#   GCP_PROJECT_ID=my-project GCP_REGION=us-east1 ./scripts/deploy-app.sh
#
# Environment Variables (with defaults):
#   GCP_PROJECT_ID - Google Cloud Project ID 
#   GCP_REGION - Deployment region (us-east1)
#   KONG_CLUSTER_ENDPOINT - Kong Konnect control plane endpoint
#   KONG_CLUSTER_TELEMETRY - Kong Konnect telemetry endpoint

set -e  # Exit on any error

# Configuration - can be overridden via environment variables or parameters
PROJECT_ID=${GCP_PROJECT_ID:-"kong-hybrid-rate-limit-demo"}
REGION=${GCP_REGION:-"us-east1"}
SERVICE_NAME=${SERVICE_NAME:-"tier-demo-api"}
IMAGE_NAME=${IMAGE_NAME:-"tier-demo-api"}
SERVICE_ACCOUNT_NAME=${SERVICE_ACCOUNT_NAME:-"kong-sa"}
VPC_CONNECTOR=${VPC_CONNECTOR:-"kong-vpc-connector"}

# Kong Konnect connection details (update with your control plane details)
KONG_CLUSTER_ENDPOINT=${KONG_CLUSTER_ENDPOINT:-"fc0b70974a.us.cp.konghq.com:443"}
KONG_CLUSTER_TELEMETRY=${KONG_CLUSTER_TELEMETRY:-"fc0b70974a.us.tp.konghq.com:443"}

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

    # Check if docker is installed
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed. Please install it first."
        exit 1
    fi

    # Check if Go is installed
    if ! command -v go &> /dev/null; then
        log_error "Go is not installed. Please install it first."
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

# Enable required GCP APIs and set up IAM permissions
enable_gcp_apis() {
    log_info "Enabling required GCP APIs..."

    # Enable APIs (idempotent - safe to run multiple times)
    gcloud services enable \
        artifactregistry.googleapis.com \
        run.googleapis.com \
        secretmanager.googleapis.com \
        --quiet 2>/dev/null || true

    log_success "GCP APIs enabled"

    # Grant Secret Manager access to Cloud Run service account
    log_info "Configuring IAM permissions for Secret Manager..."
    PROJECT_NUMBER=$(gcloud projects describe $PROJECT_ID --format="value(projectNumber)")
    
    # Check if binding already exists to avoid duplicate messages
    if ! gcloud projects get-iam-policy $PROJECT_ID --format=json 2>/dev/null | \
        grep -q "${PROJECT_NUMBER}-compute@developer.gserviceaccount.com.*secretmanager.secretAccessor"; then
        gcloud projects add-iam-policy-binding $PROJECT_ID \
            --member="serviceAccount:${PROJECT_NUMBER}-compute@developer.gserviceaccount.com" \
            --role="roles/secretmanager.secretAccessor" \
            --quiet 2>/dev/null || true
        log_success "Secret Manager access granted to Cloud Run service account"
    else
        log_info "Secret Manager access already configured"
    fi
}

# Validate Go application
validate_app() {
    log_info "Validating Go application..."

    # Check if required files exist
    if [ ! -f "cmd/api/main.go" ]; then
        log_error "cmd/api/main.go not found - make sure you're in the project root"
        exit 1
    fi

    if [ ! -f "go.mod" ]; then
        log_error "go.mod not found in current directory"
        exit 1
    fi

    # Test the Go application builds successfully
    if ! go build -o /tmp/test-build ./cmd/api/; then
        log_error "Go application failed to build"
        exit 1
    fi

    rm -f /tmp/test-build
    log_success "Go application validation passed"
}

# Build and push Docker image
build_and_push() {
    log_info "Building and pushing Docker image..."

    # Configure Docker to use gcloud as a credential helper
    gcloud auth configure-docker --quiet

    # Build the Docker image for linux/amd64 platform
    docker build --platform linux/amd64 -f Dockerfile.app -t gcr.io/${PROJECT_ID}/${IMAGE_NAME} .

    # Push the image to Google Container Registry
    docker push gcr.io/${PROJECT_ID}/${IMAGE_NAME}

    log_success "Docker image built and pushed to gcr.io/${PROJECT_ID}/${IMAGE_NAME}"
}

# Removed: deploy_kong_dataplane() function
# Kong deployment is now handled separately via ./scripts/deploy-kong-dataplane.sh

# Deploy to Cloud Run
deploy_to_cloud_run() {
    log_info "Deploying Go API to Cloud Run..."

    # Deploy the service
    gcloud run deploy $SERVICE_NAME \
        --image=gcr.io/${PROJECT_ID}/${IMAGE_NAME} \
        --platform=managed \
        --region=$REGION \
        --allow-unauthenticated \
        --memory=512Mi \
        --cpu=1000m \
        --concurrency=1000 \
        --max-instances=100 \
        --min-instances=0 \
        --timeout=300s \
        --port=8080 \
        --ingress=all \
        --quiet

    log_success "Application deployed to Cloud Run"

    # Get the service URL
    SERVICE_URL=$(gcloud run services describe $SERVICE_NAME --region=$REGION --format="value(status.url)")
    log_info "Service URL: $SERVICE_URL"
}

# Test the deployment
test_deployment() {
    log_info "Testing the deployment..."

    # Get the service URL
    SERVICE_URL=$(gcloud run services describe $SERVICE_NAME --region=$REGION --format="value(status.url)")

    # Wait a moment for the service to be fully ready
    sleep 10

    # Test the health endpoint
    if curl -s -f "${SERVICE_URL}/health" > /dev/null; then
        log_success "Go API is running and healthy"
    else
        log_warning "Health check failed - service may still be starting up"
        log_info "Test manually: curl ${SERVICE_URL}/health"
    fi
}


# Main deployment function
main() {
    # Change to project root directory
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
    cd "$PROJECT_ROOT"
    
    log_info "Starting Go Demo API deployment..."
    log_info "Project: $PROJECT_ID"
    log_info "Region: $REGION"
    log_info "Service: $SERVICE_NAME"
    log_info "Working directory: $(pwd)"

    check_prerequisites
    enable_gcp_apis
    validate_app
    build_and_push
    deploy_to_cloud_run
    test_deployment

    echo ""
    log_success "=== STEP 1 COMPLETE: GO API DEPLOYED ==="
    echo ""
    
    SERVICE_URL=$(gcloud run services describe $SERVICE_NAME --region=$REGION --format="value(status.url)")
    log_info "Service URL: $SERVICE_URL"
    echo ""
    
    log_info "Next Step - Deploy Kong Dataplane:"
    log_info "  ./scripts/deploy-kong-dataplane.sh"
    echo ""
    log_info "See DEPLOYMENT.md for complete instructions."
}

# Handle cleanup on exit (remove any temporary files if created)
cleanup() {
    # Remove any temporary files if they exist
    rm -f /tmp/test-build
}

trap cleanup EXIT

# Run main deployment
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    main "$@"
fi