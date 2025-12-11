#!/bin/bash

# Complete Project Cleanup Script
# Deletes ALL resources from a GCP project (DANGEROUS)
# 

set -e

PROJECT_ID=${GCP_PROJECT_ID:-"kong-hybrid-rate-limit-demo"}
REGION=${GCP_REGION:-"us-east1"}

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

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

# Safety check
confirm_deletion() {
    echo "This will DELETE ALL RESOURCES from project: ${PROJECT_ID}"
    echo ""
    echo "Resources to be deleted:"
    echo "• Cloud Run services: tier-demo-api, kong-dataplane"
    echo "• Container image: tier-demo-api"
    echo "• Secrets: kong-cluster-cert, kong-cluster-cert-key"
    echo ""
    echo -e "${RED}THIS OPERATION IS IRREVERSIBLE!${NC}"
    echo ""
    read -p "Type 'DELETE' to confirm: " confirmation
    
    if [ "$confirmation" != "DELETE" ]; then
        echo "Operation cancelled."
        exit 0
    fi
    
    echo ""
    log_warning "Starting deletion in 5 seconds... Press Ctrl+C to cancel"
    sleep 5
}

# Set project context
set_project() {
    log_info "Setting project context to: $PROJECT_ID"
    gcloud config set project $PROJECT_ID
    log_success "Project context set"
}

# Delete Cloud Run services
delete_cloud_run_services() {
    log_info "Deleting Cloud Run services..."
    
    services=(
        "tier-demo-api"
        "kong-dataplane"
    )
    
    for service in "${services[@]}"; do
        log_info "Deleting Cloud Run service: $service"
        gcloud run services delete $service --region=$REGION --quiet 2>/dev/null || log_warning "Service $service not found or already deleted"
    done
    
    log_success "Cloud Run services deleted"
}

# Delete VPC networks
# VPC resources have been removed (no longer created by deployment scripts)

# Delete container images
delete_container_images() {
    log_info "Deleting container image..."
    
    # Only tier-demo-api image is created by current deployment
    log_info "Deleting container image: gcr.io/$PROJECT_ID/tier-demo-api"
    gcloud container images delete gcr.io/$PROJECT_ID/tier-demo-api --quiet --force-delete-tags 2>/dev/null || log_warning "Image not found"
    
    log_success "Container image deleted"
}

# Delete secrets
delete_secrets() {
    log_info "Deleting secrets..."
    
    # Get project number for service account
    PROJECT_NUMBER=$(gcloud projects describe $PROJECT_ID --format="value(projectNumber)" 2>/dev/null)
    COMPUTE_SA="${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"
    
    secrets=(
        "kong-cluster-cert"
        "kong-cluster-cert-key"
    )
    
    for secret in "${secrets[@]}"; do
        # Remove IAM policy binding first (if it exists)
        if gcloud secrets describe $secret --quiet 2>/dev/null; then
            log_info "Removing IAM permissions for secret: $secret"
            gcloud secrets remove-iam-policy-binding $secret \
                --member="serviceAccount:${COMPUTE_SA}" \
                --role="roles/secretmanager.secretAccessor" \
                --quiet 2>/dev/null || true
        fi
        
        # Delete the secret
        log_info "Deleting secret: $secret"
        gcloud secrets delete $secret --quiet 2>/dev/null || log_warning "Secret $secret not found"
    done
    
    log_success "Secrets and IAM permissions deleted"
}

# Service accounts are no longer created by deployment scripts (uses default compute SA)

# Main cleanup function
main() {
    echo -e "${RED} GCP PROJECT COMPLETE CLEANUP${NC}"
    echo "=================================="
    echo ""
    echo "Project: ${PROJECT_ID}"
    echo "Region: ${REGION}"
    echo ""
    
    confirm_deletion
    set_project
    
    echo ""
    log_info "Starting complete project cleanup..."
    echo ""
    
    delete_cloud_run_services
    delete_container_images
    delete_secrets
    
    echo ""
    log_success "Complete project cleanup finished."
    echo ""
    log_info "All resources have been deleted from project: ${PROJECT_ID}"
    log_info "The project itself still exists but is now empty."
    echo ""
    log_warning "To delete the project entirely, run:"
    echo "  gcloud projects delete ${PROJECT_ID}"
}

# Safety check - ensure we're targeting the right project
if [ "$(gcloud config get-value project)" != "$PROJECT_ID" ]; then
    log_error "Current project is not $PROJECT_ID"
    log_info "Run: gcloud config set project $PROJECT_ID"
    exit 1
fi

# Run main cleanup
main "$@"
