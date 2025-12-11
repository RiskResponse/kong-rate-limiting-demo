# Deployment Guide

Guide to deploying the API Rate Limiting Demo with Kong Gateway.

---

## Overview

This guide will help you deploy:
- **Go API** - Small sample API on Cloud Run (no external dependencies)
- **Kong Dataplane** - API Gateway on Cloud Run, connected to Kong Konnect
- **Kong Gateway Config** - Services, routes, consumers, and rate limiting policies

**Architecture:**

```
┌─────────────┐     ┌───────────────────────┐     ┌─────────────────────┐
│   Client    │────▶│  Kong Dataplane       │────▶│  Go API             │
│  (Internet) │     │  (Cloud Run + Konnect)│     │  (Cloud Run)        │
└─────────────┘     └───────────────────────┘     └─────────────────────┘
                              │
                              ▼
                    ┌─────────────────────┐
                    │  Kong Konnect       │
                    │  (Control Plane)    │
                    └─────────────────────┘
```

**Deployment Order:**
1. **Setup** — GCP auth, Konnect token, control plane, certificates
2. **Deploy Go API** — Your backend service (must exist before Kong can route to it)
3. **Deploy Kong Dataplane** — The gateway that enforces policies
4. **Configure Kong** — Create services, routes, consumers, rate limits

**Time to deploy:** ~15 minutes

---

## Prerequisites

### Required Tools

Ensure you have these tools installed:

```bash
gcloud --version    # Google Cloud CLI
docker --version    # Docker Desktop (for building images)
```

If not installed:
- **gcloud CLI**: https://cloud.google.com/sdk/docs/install
- **Docker Desktop**: https://www.docker.com/products/docker-desktop

### Required Accounts

1. **Google Cloud Project** with billing enabled
   - Create at: https://console.cloud.google.com

2. **Kong Konnect Account** (free trial available for 30 days)
   - Sign up at: https://cloud.konghq.com
   - Used to create the control plane and API keys

### GCP APIs & Permissions (Automated)

The `deploy-app.sh` script automatically:
- Enables required APIs (Artifact Registry, Cloud Run, Secret Manager)
- Grants Secret Manager access to the Cloud Run service account

No manual API enablement is needed — just ensure your GCP project exists and has billing enabled.

---

## Setup

Complete these one-time setup steps before deployment.

### 1. Authenticate with Google Cloud

```bash
# Log in to Google Cloud
gcloud auth login

# Set your project
gcloud config set project YOUR_PROJECT_ID

# Verify authentication
gcloud config list
```

### 2. Get Kong Konnect Personal Access Token

You need a Konnect API token for both control plane creation and gateway configuration.

1. Log in to Kong Konnect: https://cloud.konghq.com
2. Click your **profile icon** (top-right) → **Personal Access Tokens**
   - Or go directly to: https://cloud.konghq.com/global/account/tokens
3. Click **Generate Token**
4. Give it a name (e.g., `rate-limit-demo`) and click **Generate**
5. **Copy the token immediately** (starts with `kpat_`) — you won't see it again!

Save it as an environment variable for the remaining steps:

```bash
export KONNECT_TOKEN="kpat_YOUR_TOKEN_HERE"
```

### 3. Create Kong Konnect Control Plane

Choose **Option A** (script) or **Option B** (UI):

#### Option A: Create via Script (Recommended)

```bash
KONNECT_TOKEN="$KONNECT_TOKEN" \
KONNECT_REGION=us \
CONTROL_PLANE_NAME=kong-hybrid-rate-limit-demo \
./scripts/create-konnect-control-plane.sh
```

The script is idempotent — if the control plane already exists, it will print its ID and exit.

#### Option B: Create via Konnect UI

1. Log in to Kong Konnect: https://cloud.konghq.com
2. Click **Gateway Manager** in the left sidebar
3. Click **+ New Control Plane** (top-right)
4. Select **Kong Gateway** → **Hybrid** mode
5. Enter name: `kong-hybrid-rate-limit-demo`
6. Click **Create**

### 4. Generate Data Plane Certificates

The Kong data plane needs TLS certificates to securely connect to the Konnect control plane.

**Steps in Kong Konnect UI:**

1. In **Gateway Manager**, click your control plane (`kong-hybrid-rate-limit-demo`)
2. Click **Data Plane Nodes** in the left sidebar
3. Click **Configure data plane** (or **New Data Plane Node** if you already have nodes)
4. **Select Platform:** Choose **Linux (Docker)** — this is correct for GCP Cloud Run
5. You'll see a Docker command with embedded certificates
6. Click **Generate Certificate** button (on the right side of the command box)
7. **Copy the entire Docker command** — it contains the certificate and key inline

> **Important:** The Konnect UI no longer provides downloadable certificate files. Instead, certificates are embedded in the Docker command as `KONG_CLUSTER_CERT` and `KONG_CLUSTER_CERT_KEY` environment variables.

**Extract and save the certificates:**

From the Docker command, you need to extract the certificate and key values. Look for these environment variables in the command:

- `KONG_CLUSTER_CERT=-----BEGIN CERTIFICATE-----...-----END CERTIFICATE-----`
- `KONG_CLUSTER_CERT_KEY=-----BEGIN PRIVATE KEY-----...-----END PRIVATE KEY-----`

Save them to files:

```bash
# Create certs directory
mkdir -p certs

# Create certificate file (paste the KONG_CLUSTER_CERT value)
cat > certs/kong-cluster.crt << 'EOF'
-----BEGIN CERTIFICATE-----
... (paste certificate content here) ...
-----END CERTIFICATE-----
EOF

# Create private key file (paste the KONG_CLUSTER_CERT_KEY value)
cat > certs/kong-cluster-key.pem << 'EOF'
-----BEGIN PRIVATE KEY-----
... (paste key content here) ...
-----END PRIVATE KEY-----
EOF

# Verify files exist
ls -la certs/
```

> ⚠️ **Important:** These certificate files are sensitive. They are already in `.gitignore` — never commit them to version control.

**Also note the Konnect endpoints from the Docker command:**

```bash
# Example values (yours will differ):
KONG_CLUSTER_CONTROL_PLANE=abc123.us.cp.konghq.com:443
KONG_CLUSTER_TELEMETRY_ENDPOINT=abc123.us.tp.konghq.com:443
```

You'll set these as environment variables when running `deploy-kong-dataplane.sh` (see Step 2 below).

---

## Deployment

Follow these three steps in order to deploy the complete system.

### Step 1: Deploy Go API

Deploy your Go API to Google Cloud Run:

```bash
./scripts/deploy-app.sh
```

**What this does:**
- Builds Docker image with your Go API
- Pushes to Google Container Registry
- Deploys to Cloud Run (us-east1 region)
- Builds and deploys the sample API to Cloud Run

**Expected output:**
```
✅ Go API deployed to Cloud Run
Service URL: https://tier-demo-api-xxxxx-uc.a.run.app
```

---

### Step 2: Deploy Kong Dataplane

Deploy Kong Dataplane node to connect to your Kong Konnect control plane.

**Prerequisites:**
- Kong certificates must be in `certs/` directory (from Setup step 4)
- Control plane must exist in Konnect (from Setup step 3)
- Konnect endpoint values from the Docker command (from Setup step 4)

**Set the Konnect endpoints and run:**

```bash
# Set these values from the Docker command you copied (your values will differ)
export KONG_CLUSTER_CONTROL_PLANE="YOUR_ID.us.cp.konghq.com:443"
export KONG_CLUSTER_SERVER_NAME="YOUR_ID.us.cp.konghq.com"
export KONG_CLUSTER_TELEMETRY_ENDPOINT="YOUR_ID.us.tp.konghq.com:443"
export KONG_CLUSTER_TELEMETRY_SERVER_NAME="YOUR_ID.us.tp.konghq.com"

# Deploy
./scripts/deploy-kong-dataplane.sh
```

**Expected output:**
```
✅ Kong Dataplane deployed to Cloud Run
Dataplane URL: https://kong-dataplane-xxxxx-uc.a.run.app
✅ Connected to Kong Konnect control plane
```

**What this does:**
- Loads certificates from `certs/` directory
- Stores certificates in GCP Secret Manager
- Deploys Kong Gateway container to Cloud Run
- Connects to Kong Konnect control plane

> **Verify in Konnect:** After deployment, check https://cloud.konghq.com → Gateway Manager → your control plane → Data Plane Nodes. You should see a new node with status "Connected".

---

### Step 3: Setup Kong Gateway

Configure Kong with rate limiting policies and API keys:

```bash
./scripts/setup-kong.sh --token kpat_YOUR_TOKEN_HERE
```

**Custom options:**
```bash
# Different Kong region (us, eu, au)
./scripts/setup-kong.sh --token YOUR_TOKEN --region eu

# Different control plane name
./scripts/setup-kong.sh --token YOUR_TOKEN --cp-name my-gateway

# Custom Go API URL (auto-detected by default)
./scripts/setup-kong.sh --token YOUR_TOKEN --go-api-url https://your-api.run.app
```

**Expected output:**
```
✅ Kong Gateway setup complete!

API Keys Created:
  free-trial-key   (5 req/min)   - tier_free_trial
  pro-key          (60 req/min)  - tier_pro
```

**What this does:**
- Creates Kong service pointing to your Go API
- Configures API key authentication plugin
- Creates 2 consumers with different rate limits and organizations
- Sets up rate limiting plugin per consumer

---

## Testing

Verify your deployment is working correctly.

### Quick Test (Recommended)

Run the automated test suite:

```bash
./scripts/test-api.sh
```

This tests both API keys, rate limiting, and authentication in one go.

### Manual Testing

#### Get Your Dataplane URL

```bash
DATA_PLANE_URL=$(gcloud run services describe kong-dataplane \
  --region=us-east1 \
  --format="value(status.url)")

echo "Dataplane URL: $DATA_PLANE_URL"
```

### Test Health Endpoint

```bash
# Basic health check
curl -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/health
```

**Expected response:**
```json
{
  "status": "healthy",
  "service": "kong-rate-limit-demo-api",
  "timestamp": "2025-12-11T12:00:00Z",
  "version": "1.0.0",
  "checks": {}
}
```

### Test WhoAmI (tier headers)

```bash
curl -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/whoami
curl -H "X-API-Key: pro-key" $DATA_PLANE_URL/api/whoami
```

### Test Rate Limiting

```bash
# This will hit rate limit after 5 requests
echo "Testing rate limiting with free-trial-key (5 req/min limit)..."
for i in {1..8}; do
  echo "Request $i:"
  curl -s -w " - Status: %{http_code}\n" \
    -H "X-API-Key: free-trial-key" \
    $DATA_PLANE_URL/api/hello | head -1
  sleep 1
done
```

**Expected behavior:**
- Requests 1-5: HTTP 200 (success)
- Requests 6-8: HTTP 429 (rate limited)

### Test Different API Keys

```bash
# Higher rate limit
curl -H "X-API-Key: pro-key" $DATA_PLANE_URL/api/health

# Higher rate limit
curl -H "X-API-Key: pro-key" $DATA_PLANE_URL/api/hello
```

---

## Reference

### API Keys

| API Key | Rate Limit | Organization ID | Use Case |
|---------|------------|----------------|----------|
| `free-trial-key` | 5 req/min | `tier_free_trial` | Free Trial tier |
| `pro-key` | 60 req/min | `tier_pro` | Pro tier |

### API Endpoints

| Endpoint | Method | Description | Auth Required |
|----------|--------|-------------|---------------|
| `/api/health` | GET | Health check with service status | Yes (API Key) |
| `/api/whoami` | GET | Shows consumer headers injected by Kong | Yes (API Key) |
| `/api/hello` | GET | Simple greeting endpoint for rate-limit testing | Yes (API Key) |
| `/` | GET | Service info and available endpoints | No |

### Environment Variables

**For deploy-app.sh:**
```bash
# Google Cloud
GCP_PROJECT_ID=your-project-id        # GCP project ID
GCP_REGION=us-east1                   # Cloud Run region

# No upstream/auth configuration is required for this demo service.
```

**For setup-kong.sh:**
```bash
--token TOKEN        # Kong Konnect Personal Access Token (required)
--region REGION      # Kong region: us, eu, au (default: us)
--cp-name NAME       # Control plane name (default: kong-hybrid-rate-limit-demo)
--go-api-url URL     # Your Go API URL (auto-detected if not provided)
```

---

## Troubleshooting

### Common Issues

| Problem | Solution |
|---------|----------|
| `gcloud not found` | Install gcloud CLI: `curl https://sdk.cloud.google.com \| bash` |
| `Project not found` | Set project: `gcloud config set project YOUR_PROJECT_ID` |
| `Docker build fails` | Ensure Docker Desktop is running |
| `Kong certificate error` | Verify certs exist in `certs/` directory with correct filenames |
| `Kong token invalid` | Get new token from https://cloud.konghq.com/global/tokens |
| `API returns 500` | Wait 2-3 minutes for services to fully start |
| `Rate limiting not working` | Wait ~2 minutes for Kong config to sync from control plane |
| `Secret not found` | Ensure Secret Manager API is enabled in your GCP project |

### Debug Commands

```bash
# List all Cloud Run services
gcloud run services list --region=us-east1

# View Go API logs
gcloud run services logs read tier-demo-api \
  --region=us-east1 \
  --limit=50

# View Kong Dataplane logs
gcloud run services logs read kong-dataplane \
  --region=us-east1 \
  --limit=50

# Check secrets
gcloud secrets list

# Verify certificate files exist
ls -la certs/

# Test Go API directly (bypasses Kong)
API_URL=$(gcloud run services describe tier-demo-api \
  --region=us-east1 \
  --format="value(status.url)")
curl $API_URL/health
```

### Getting Help

- **Kong Documentation**: https://docs.konghq.com
- **Cloud Run Documentation**: https://cloud.google.com/run/docs
- **Project Issues**: Check the repository issues page

---

## Cleanup

To remove all deployed resources:

```bash
./scripts/cleanup-gcp-dev-project.sh
```

This will delete:
- Cloud Run services (tier-demo-api, kong-dataplane)
- Secrets (kong-cluster-cert, kong-cluster-cert-key)
- Container images
- Service accounts

**Note:** This is irreversible. Type `DELETE` when prompted to confirm.

---

## Quick Reference

Once everything is deployed, here's your quick start guide:

```bash
# Get your dataplane URL
DATA_PLANE_URL=$(gcloud run services describe kong-dataplane \
  --region=us-east1 --format="value(status.url)")

# Test API
curl -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/health

# View logs
gcloud run services logs read tier-demo-api --region=us-east1 --tail

# Update deployment
./scripts/deploy-app.sh  # Redeploy with changes
```
