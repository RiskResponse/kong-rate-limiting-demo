#!/bin/bash

# Kong Gateway Setup Script
# Non-interactive Kong Konnect configuration with API keys and rate limiting
# Usage: ./scripts/setup-kong.sh --token TOKEN [OPTIONS]
# 
# Required Environment Variables or Parameters:
# KONNECT_TOKEN - Your Kong Konnect Personal Access Token
# KONNECT_REGION - us, eu, or au (default: us)
# CONTROL_PLANE_NAME - Name of your control plane (default: kong-hybrid-rate-limit-demo)
# GO_API_URL - Your Go API URL (auto-detected if not provided)

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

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

# Show usage
show_usage() {
    echo "Kong Gateway Setup Script"
    echo "========================="
    echo ""
    echo "Usage: $0 --token TOKEN [OPTIONS]"
    echo ""
    echo "Required:"
    echo "  --token TOKEN        Kong Konnect Personal Access Token"
    echo ""
    echo "Optional:"
    echo "  --region REGION      Konnect region: us, eu, au (default: us)"
    echo "  --cp-name NAME       Control plane name (default: kong-hybrid-rate-limit-demo)"
    echo "  --go-api-url URL     Your Go API URL (auto-detected if not provided)"
    echo "  --help               Show this help message"
    echo ""
    echo "Environment Variables (alternative to parameters):"
    echo "  KONNECT_TOKEN        Same as --token"
    echo "  KONNECT_REGION       Same as --region"
    echo "  CONTROL_PLANE_NAME   Same as --cp-name"
    echo "  GO_API_URL           Same as --go-api-url"
    echo ""
    echo "Examples:"
    echo "  $0 --token kpat_abc123..."
    echo "  $0 --token kpat_abc123... --region eu --cp-name my-gateway"
    echo "  KONNECT_TOKEN=kpat_abc123... $0"
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --token)
                KONNECT_TOKEN="$2"
                shift 2
                ;;
            --region)
                KONNECT_REGION="$2"
                shift 2
                ;;
            --cp-name)
                CONTROL_PLANE_NAME="$2"
                shift 2
                ;;
            --go-api-url)
                GO_API_URL="$2"
                shift 2
                ;;
            --help)
                show_usage
                exit 0
                ;;
            *)
                log_error "Unknown parameter: $1"
                show_usage
                exit 1
                ;;
        esac
    done
}

# Set defaults
set_defaults() {
    KONNECT_REGION=${KONNECT_REGION:-"us"}
    CONTROL_PLANE_NAME=${CONTROL_PLANE_NAME:-"kong-hybrid-rate-limit-demo"}
    
    # Auto-detect Go API URL if not provided
    if [ -z "$GO_API_URL" ]; then
        log_info "Auto-detecting Go API URL..."
        SERVICE_NAME=${SERVICE_NAME:-"tier-demo-api"}
        GCP_REGION=${GCP_REGION:-"us-east1"}
        GO_API_URL=$(gcloud run services describe "$SERVICE_NAME" --region="$GCP_REGION" --format="value(status.url)" 2>/dev/null || echo "")
        if [ -z "$GO_API_URL" ]; then
            log_error "Could not auto-detect Go API URL. Please provide --go-api-url"
            exit 1
        fi
        log_info "Detected Go API URL: $GO_API_URL"
    fi
    
    # Set Konnect API base URL
    case $KONNECT_REGION in
        us)
            KONNECT_API_BASE="https://us.api.konghq.com"
            ;;
        eu)
            KONNECT_API_BASE="https://eu.api.konghq.com"
            ;;
        au)
            KONNECT_API_BASE="https://au.api.konghq.com"
            ;;
        *)
            log_error "Invalid region: $KONNECT_REGION. Must be us, eu, or au"
            exit 1
            ;;
    esac
}

# Validate inputs
validate_inputs() {
    if [ -z "$KONNECT_TOKEN" ]; then
        log_error "Kong Konnect Personal Access Token is required"
        echo "Get it from: https://cloud.konghq.com/global/tokens"
        show_usage
        exit 1
    fi
    
    if [[ ! $KONNECT_TOKEN =~ ^kpat_ ]]; then
        log_error "Invalid token format. Token should start with 'kpat_'"
        exit 1
    fi
    
    log_success "Input validation passed"
}

# Get control plane ID
get_control_plane_id() {
    log_info "Finding control plane ID for: $CONTROL_PLANE_NAME"
    
    CONTROL_PLANE_ID=$(curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
        "$KONNECT_API_BASE/v2/control-planes" | \
        jq -r ".data[] | select(.name == \"$CONTROL_PLANE_NAME\") | .id" 2>/dev/null || echo "")
    
    if [ -z "$CONTROL_PLANE_ID" ] || [ "$CONTROL_PLANE_ID" = "null" ]; then
        log_error "Control plane '$CONTROL_PLANE_NAME' not found"
        log_info "Available control planes:"
        curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
            "$KONNECT_API_BASE/v2/control-planes" | \
            jq -r '.data[] | "- " + .name' 2>/dev/null || echo "Could not list control planes"
        exit 1
    fi
    
    log_success "Found control plane ID: $CONTROL_PLANE_ID"
}

# Create or update service
create_service() {
    log_info "Creating/updating go-demo-service..."
    
    # Try to get existing service first
    EXISTING_SERVICE=$(curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
        "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/services" | \
        jq -r '.data[] | select(.name == "go-demo-service") | .id' 2>/dev/null || echo "")
    
    if [ -n "$EXISTING_SERVICE" ] && [ "$EXISTING_SERVICE" != "null" ]; then
        log_info "Updating existing service: $EXISTING_SERVICE"
        SERVICE_RESPONSE=$(curl -s -X PATCH \
            -H "Authorization: Bearer $KONNECT_TOKEN" \
            -H "Content-Type: application/json" \
            "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/services/$EXISTING_SERVICE" \
            -d "{\"url\": \"$GO_API_URL\"}")
        SERVICE_ID="$EXISTING_SERVICE"
    else
        log_info "Creating new service..."
        SERVICE_RESPONSE=$(curl -s -X POST \
            -H "Authorization: Bearer $KONNECT_TOKEN" \
            -H "Content-Type: application/json" \
            "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/services" \
            -d "{
                \"name\": \"go-demo-service\",
                \"url\": \"$GO_API_URL\",
                \"tags\": [\"go-api\", \"demo\"]
            }")
        SERVICE_ID=$(echo "$SERVICE_RESPONSE" | jq -r '.id' 2>/dev/null)
    fi
    
    if [ "$SERVICE_ID" = "null" ] || [ -z "$SERVICE_ID" ]; then
        log_error "Failed to create/update service"
        echo "Response: $SERVICE_RESPONSE"
        exit 1
    fi
    
    log_success "Service ready with ID: $SERVICE_ID"
}

# Create routes
create_routes() {
    log_info "Creating routes..."
    
    # Route configurations - paths are forwarded as-is to Go API
    # Go API handles both /api/* and /* paths, so we don't strip paths
    routes=(
        "api-health:{\"name\": \"api-health\", \"paths\": [\"/api/health\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"health\"], \"strip_path\": false}"
        "api-whoami:{\"name\": \"api-whoami\", \"paths\": [\"/api/whoami\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"whoami\"], \"strip_path\": false}"
        "api-hello:{\"name\": \"api-hello\", \"paths\": [\"/api/hello\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"hello\"], \"strip_path\": false}"
        "api-root:{\"name\": \"api-root\", \"paths\": [\"/api/\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"info\"], \"strip_path\": false}"
        "health:{\"name\": \"health\", \"paths\": [\"/health\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"health\"], \"strip_path\": false}"
        "whoami:{\"name\": \"whoami\", \"paths\": [\"/whoami\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"whoami\"], \"strip_path\": false}"
        "hello:{\"name\": \"hello\", \"paths\": [\"/hello\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"hello\"], \"strip_path\": false}"
        "root:{\"name\": \"root\", \"paths\": [\"/\"], \"methods\": [\"GET\"], \"tags\": [\"api-route\", \"info\"], \"strip_path\": false}"
    )
    
    for route_def in "${routes[@]}"; do
        IFS=':' read -r route_name route_config <<< "$route_def"
        
        log_info "Creating route: $route_name"
        
        ROUTE_RESPONSE=$(curl -s -X POST \
            -H "Authorization: Bearer $KONNECT_TOKEN" \
            -H "Content-Type: application/json" \
            "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/services/$SERVICE_ID/routes" \
            -d "$route_config")
        
        ROUTE_ID=$(echo "$ROUTE_RESPONSE" | jq -r '.id' 2>/dev/null)
        
        if [ "$ROUTE_ID" = "null" ] || [ -z "$ROUTE_ID" ]; then
            log_warning "Failed to create route $route_name (may already exist)"
        else
            log_success "Created route $route_name with ID: $ROUTE_ID"
        fi
    done
}

# Enable key authentication globally
enable_key_auth() {
    log_info "Ensuring key authentication is enabled..."
    
    # Check if key-auth plugin already exists
    EXISTING_AUTH=$(curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
        "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/plugins" | \
        jq -r '.data[] | select(.name == "key-auth") | .id' 2>/dev/null || echo "")
    
    if [ -n "$EXISTING_AUTH" ] && [ "$EXISTING_AUTH" != "null" ]; then
        log_success "Key authentication already enabled"
        return
    fi
    
    AUTH_RESPONSE=$(curl -s -X POST \
        -H "Authorization: Bearer $KONNECT_TOKEN" \
        -H "Content-Type: application/json" \
        "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/plugins" \
        -d '{
            "name": "key-auth",
            "config": {
                "key_names": ["X-API-Key", "apikey"]
            },
            "tags": ["authentication"]
        }')
    
    AUTH_ID=$(echo "$AUTH_RESPONSE" | jq -r '.id' 2>/dev/null)
    
    if [ "$AUTH_ID" = "null" ] || [ -z "$AUTH_ID" ]; then
        log_warning "Failed to create key-auth plugin (may already exist)"
    else
        log_success "Enabled key authentication with ID: $AUTH_ID"
    fi
}

# Enable request transformer to pass consumer headers
enable_request_transformer() {
    log_info "Enabling consumer header forwarding..."
    
    # Check if request-transformer already exists
    EXISTING_TRANSFORMER=$(curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
        "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/plugins" | \
        jq -r '.data[] | select(.name == "request-transformer") | .id' 2>/dev/null || echo "")
    
    if [ -n "$EXISTING_TRANSFORMER" ] && [ "$EXISTING_TRANSFORMER" != "null" ]; then
        log_success "Request transformer already configured"
        return
    fi
    
    TRANSFORMER_RESPONSE=$(curl -s -X POST \
        -H "Authorization: Bearer $KONNECT_TOKEN" \
        -H "Content-Type: application/json" \
        "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/plugins" \
        -d '{
            "name": "request-transformer",
            "config": {
                "add": {
                    "headers": [
                        "X-Consumer-Custom-ID:{consumer.custom_id}",
                        "X-Consumer-Username:{consumer.username}"
                    ]
                }
            }
        }')
    
    TRANSFORMER_ID=$(echo "$TRANSFORMER_RESPONSE" | jq -r '.id' 2>/dev/null)
    
    if [ "$TRANSFORMER_ID" = "null" ] || [ -z "$TRANSFORMER_ID" ]; then
        log_warning "Failed to create request-transformer plugin"
    else
        log_success "Enabled consumer header forwarding with ID: $TRANSFORMER_ID"
    fi
}

# Cleanup existing configuration (for idempotent runs)
cleanup_existing_config() {
    log_info "Cleaning up existing configuration..."
    
    # Delete existing consumers (demo-user-*)
    log_info "Removing existing consumers..."
    EXISTING_CONSUMERS=$(curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
        "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/consumers" | \
        jq -r '.data[] | select(.username | startswith("demo-user-")) | .id' 2>/dev/null || echo "")
    
    if [ -n "$EXISTING_CONSUMERS" ]; then
        COUNT=0
        echo "$EXISTING_CONSUMERS" | while read -r consumer_id; do
            if [ -n "$consumer_id" ]; then
                curl -s -X DELETE \
                    -H "Authorization: Bearer $KONNECT_TOKEN" \
                    "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/consumers/$consumer_id" > /dev/null
                COUNT=$((COUNT + 1))
            fi
        done
        log_success "Removed existing demo consumers"
    else
        log_info "No existing consumers to remove"
    fi
    
    # Delete existing routes (api-*, health, root)
    log_info "Removing existing routes..."
    EXISTING_ROUTES=$(curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
        "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/routes" | \
        jq -r '.data[] | select(.name | test("^(api-|health|root)")) | .id' 2>/dev/null || echo "")
    
    if [ -n "$EXISTING_ROUTES" ]; then
        COUNT=0
        echo "$EXISTING_ROUTES" | while read -r route_id; do
            if [ -n "$route_id" ]; then
                curl -s -X DELETE \
                    -H "Authorization: Bearer $KONNECT_TOKEN" \
                    "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/routes/$route_id" > /dev/null
                COUNT=$((COUNT + 1))
            fi
        done
        log_success "Removed existing demo routes"
    else
        log_info "No existing routes to remove"
    fi
    
    log_success "Cleanup complete - ready for fresh configuration"
    echo ""
}

# Create consumers with API keys and rate limiting
create_consumers() {
    log_info "Creating consumers with API keys and rate limiting..."
    
    # Consumer configurations: username rate_limit api_key custom_id
    # custom_id is forwarded as X-Consumer-Custom-ID (useful for identifying the customer's tier)
    consumers=(
        "free-trial 5 free-trial-key tier_free_trial"
        "pro 60 pro-key tier_pro"
    )
    
    for consumer_def in "${consumers[@]}"; do
        read -r consumer_name rate_limit api_key custom_id <<< "$consumer_def"
        
        log_info "Creating consumer: $consumer_name (${rate_limit} req/min)"
        
        # Create consumer
        CONSUMER_RESPONSE=$(curl -s -X POST \
            -H "Authorization: Bearer $KONNECT_TOKEN" \
            -H "Content-Type: application/json" \
            "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/consumers" \
            -d "{
                \"username\": \"$consumer_name\",
                \"custom_id\": \"$custom_id\",
                \"tags\": [\"api-consumer\"]
            }")
        
        CONSUMER_ID=$(echo "$CONSUMER_RESPONSE" | jq -r '.id' 2>/dev/null)
        
        if [ "$CONSUMER_ID" = "null" ] || [ -z "$CONSUMER_ID" ]; then
            log_warning "Consumer $consumer_name may already exist, continuing..."
            # Try to get existing consumer ID
            CONSUMER_ID=$(curl -s -H "Authorization: Bearer $KONNECT_TOKEN" \
                "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/consumers" | \
                jq -r ".data[] | select(.username == \"$consumer_name\") | .id" 2>/dev/null || echo "")
        else
            log_success "Created consumer $consumer_name with ID: $CONSUMER_ID"
        fi
        
        # Ensure we have a valid consumer ID
        if [ -z "$CONSUMER_ID" ] || [ "$CONSUMER_ID" = "null" ]; then
            log_error "Failed to create or retrieve consumer $consumer_name"
            log_info "Response: $CONSUMER_RESPONSE"
            continue
        fi
        
        if [ -n "$CONSUMER_ID" ] && [ "$CONSUMER_ID" != "null" ]; then
            # Add API key
            KEY_RESPONSE=$(curl -s -X POST \
                -H "Authorization: Bearer $KONNECT_TOKEN" \
                -H "Content-Type: application/json" \
                "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/consumers/$CONSUMER_ID/key-auth" \
                -d "{\"key\": \"$api_key\"}")
            
            # Add rate limiting
            RATE_LIMIT_RESPONSE=$(curl -s -X POST \
                -H "Authorization: Bearer $KONNECT_TOKEN" \
                -H "Content-Type: application/json" \
                "$KONNECT_API_BASE/v2/control-planes/$CONTROL_PLANE_ID/core-entities/consumers/$CONSUMER_ID/plugins" \
                -d "{
                    \"name\": \"rate-limiting\",
                    \"config\": {
                        \"minute\": $rate_limit,
                        \"policy\": \"local\"
                    }
                }")
            
            log_success "Configured $consumer_name: $custom_id with API key: $api_key (${rate_limit} req/min)"
        fi
    done
}

# Test the configuration
test_configuration() {
    log_info "Testing Kong configuration..."
    
    # Wait for config to sync
    log_info "Waiting for configuration to sync..."
    sleep 10
    
    # Test via Kong Dataplane
    DATA_PLANE_URL=$(gcloud run services describe kong-dataplane --region=us-east1 --format="value(status.url)" 2>/dev/null || echo "")
    
    if [ -n "$DATA_PLANE_URL" ]; then
        log_info "Testing via Kong Dataplane: $DATA_PLANE_URL"
        TEST_RESPONSE=$(curl -s -w "%{http_code}" -o /dev/null \
            -H "X-API-Key: free-trial-key" \
            "$DATA_PLANE_URL/api/hello" || echo "000")
        
        if [ "$TEST_RESPONSE" = "200" ]; then
            log_success "✅ Kong test passed! API is accessible via Kong Dataplane"
        else
            log_warning "⚠️  Test returned HTTP $TEST_RESPONSE (may need a few minutes for config to sync)"
            log_info "Try testing manually: curl -H 'X-API-Key: free-trial-key' $DATA_PLANE_URL/api/hello"
        fi
    else
        log_warning "Kong Dataplane not found. Please deploy it first: ./scripts/deploy-kong-dataplane.sh"
    fi
}

# Main function
main() {
    echo "🚀 Kong Gateway Setup"
    echo "===================="
    echo ""
    
    parse_args "$@"
    set_defaults
    validate_inputs
    
    log_info "Configuration:"
    log_info "  Region: $KONNECT_REGION"
    log_info "  Control Plane: $CONTROL_PLANE_NAME"
    log_info "  Go API URL: $GO_API_URL"
    log_info "  Konnect API: $KONNECT_API_BASE"
    echo ""
    
    get_control_plane_id
    cleanup_existing_config
    create_service
    create_routes
    enable_key_auth
    enable_request_transformer
    create_consumers
    test_configuration
    
    echo ""
    log_success "🎉 Kong Gateway setup complete!"
    echo ""
    echo "📋 API Keys Created:"
    echo "  free-trial-key  (5 req/min)   - tier_free_trial"
    echo "  pro-key         (60 req/min)  - tier_pro"
    echo ""
    echo "🧪 Test your setup:"
    DATA_PLANE_URL=$(gcloud run services describe kong-dataplane --region=us-east1 --format="value(status.url)" 2>/dev/null)
    
    if [ -n "$DATA_PLANE_URL" ]; then
        echo "  # Test via Kong Dataplane with rate limiting:"
        echo "  curl -H 'X-API-Key: free-trial-key' $DATA_PLANE_URL/api/whoami"
        echo "  curl -H 'X-API-Key: pro-key' $DATA_PLANE_URL/api/whoami"
        echo ""
        echo "  # Test rate limiting (will hit limit after 5 requests):"
        echo "  for i in {1..8}; do curl -s -o /dev/null -w \"%{http_code}\\n\" -H 'X-API-Key: free-trial-key' $DATA_PLANE_URL/api/hello; done"
    else
        echo "  # Kong Dataplane not found. Deploy it first:"
        echo "  ./scripts/deploy-kong-dataplane.sh"
    fi
}

# Run main function with all arguments
main "$@"
