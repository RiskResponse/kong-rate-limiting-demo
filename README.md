# Kong Hybrid Rate Limiting Demo (Customer Tiers)

Sample Go API + Kong Konnect Hybrid showing tiered rate limiting (Free Trial = 5 req/min) on GCP Cloud Run.

## 🏗️ **What This Is**

A production-ready demonstration of:
- **Go API** with clean package architecture  
- **Kong Gateway** with rate limiting and API key authentication
- **Customer tiers** enforced at the gateway (example: Free Trial vs Pro)
- **Cloud-native deployment** on Google Cloud Run

## 🚀 **Quick Start**

> **Prerequisites:** Complete the Setup section in [DEPLOYMENT.md](DEPLOYMENT.md) first (GCP auth, Konnect token, control plane, certificates).

### **3-Command Deployment**
```bash
# 1. Deploy Go API (backend service)
./scripts/deploy-app.sh

# 2. Deploy Kong Dataplane Node (requires certs in certs/ directory)
./scripts/deploy-kong-dataplane.sh

# 3. Configure Kong Gateway (services, routes, consumers, rate limits)
./scripts/setup-kong.sh --token kpat_YOUR_TOKEN_HERE

# 4. Run the test suite
./scripts/test-api.sh
```

**Result**: Live API with rate limiting through Kong hybrid gateway

### **Test It**
```bash
# Get your Kong Dataplane URL
DATA_PLANE_URL=$(gcloud run services describe kong-dataplane --region=${GCP_REGION:-us-east1} --format="value(status.url)")

# Test Free Trial (5 req/min)
curl -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/whoami

# Test rate limiting (run multiple times)
for i in {1..8}; do
  curl -s -o /dev/null -w "%{http_code}\n" -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/hello
done
```

**Expected**: First 5 requests succeed, rest get rate limited (HTTP 429)

## 🏗️ **Architecture**

```
┌─────────┐    ┌──────────────────┐    ┌─────────────┐
│ Client  │───▶│ Kong Dataplane   │───▶│   Go API    │
│         │    │ (Cloud Run)      │    │ (Cloud Run) │
└─────────┘    └────────┬─────────┘    └─────────────┘
                        │
               ┌────────▼─────────┐
               │  Kong Konnect    │
               │ (Control Plane)  │
               └──────────────────┘
```

**Components:**
- **Kong Control Plane**: Kong Konnect (managed service) - manages configuration
- **Kong Dataplane**: Google Cloud Run (your infrastructure) - handles traffic
- **Go API**: Sample service used to validate tiered rate limiting behavior
- **Hybrid Mode**: Control plane in cloud, data plane on your infrastructure

## 🔑 **API Keys & Rate Limits**

| API Key | Rate Limit | Tier ID | Use Case |
|---------|------------|----------------|----------|
| `free-trial-key` | 5 req/min | `tier_free_trial` | Free Trial tier |
| `pro-key` | 60 req/min | `tier_pro` | Pro tier |

## 📊 **API Endpoints**

| Endpoint | Method | Description | Returns |
|----------|--------|-------------|---------|
| `/api/health` | GET | Health check with dependency status | Service status |
| `/api/whoami` | GET | Shows consumer headers injected by Kong | JSON |
| `/api/hello` | GET | Simple endpoint for rate-limit testing | JSON |
| `/api/` | GET | Service information | Endpoint list |

## 🛡️ **Security Features**

- ✅ **API Key Authentication** - Kong validates keys before routing
- ✅ **Rate Limiting** - Configurable per consumer tier  
- ✅ **Consumer Scoping** - Each consumer identified via Kong headers
- ✅ **Security Headers** - CSP, HSTS, XSS protection
- ✅ **Request Size Limits** - Protection against large payloads

## 📁 **Project Structure**

```
kong-hybrid-rate-limit-tiers-demo/
├── cmd/api/main.go              # Application entry point
├── internal/                    # Organized packages
│   ├── (no auth dependencies)   # Demo service is self-contained
│   ├── config/                  # Environment-based configuration  
│   ├── handlers/                # HTTP handlers & tests
│   ├── logger/                  # Structured logging (zerolog)
│   ├── middleware/              # Security & logging middleware
│   └── server/                  # Server lifecycle management
├── scripts/
│   ├── deploy-app.sh            # Deploy Go API
│   ├── deploy-kong-dataplane.sh # Deploy Kong Dataplane Node
│   ├── setup-kong.sh            # Configure Kong Gateway
│   ├── test-api.sh              # Test both API keys & rate limiting
│   ├── create-konnect-control-plane.sh # Create Kong Konnect control plane
│   └── cleanup-gcp-dev-project.sh # Cleanup GCP resources
├── certs/                       # Kong cluster certificates (see certs/README.md)
│   ├── README.md               # Certificate setup instructions
│   └── .gitkeep                # Preserve directory structure
├── config.env.sample           # Environment variables template
├── Dockerfile.app              # Container configuration
├── go.mod                      # Dependencies
├── .gitignore                  # Git ignore rules
├── README.md                   # This file
└── DEPLOYMENT.md               # Complete deployment guide
```

## 🧪 **Testing Examples**

### **Basic API Tests**
```bash
# Get your Kong Dataplane URL
DATA_PLANE_URL=$(gcloud run services describe kong-dataplane --region=us-east1 --format="value(status.url)")

# Test via Kong Dataplane (with rate limiting and API key auth)
curl -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/health
curl -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/whoami
```

### **Rate Limiting Demonstration**
```bash
# Get your dataplane URL
DATA_PLANE_URL=$(gcloud run services describe kong-dataplane --region=us-east1 --format="value(status.url)")

# This will show rate limiting in action
echo "Testing rate limiting with free-trial-key (5 req/min)..."
for i in {1..8}; do
  echo "Request $i:"
  curl -s -w "Status: %{http_code}\n" \
    -H "X-API-Key: free-trial-key" \
    $DATA_PLANE_URL/api/hello | head -1
done
```

### **Organization Scoping Test**  
```bash
# Get your dataplane URL
DATA_PLANE_URL=$(gcloud run services describe kong-dataplane --region=us-east1 --format="value(status.url)")

# Each API key returns only their organization data
curl -H "X-API-Key: free-trial-key" $DATA_PLANE_URL/api/whoami
curl -H "X-API-Key: pro-key" $DATA_PLANE_URL/api/whoami
```

## 🎯 **What Makes This Special**

- **🔄 Hybrid Kong Architecture** - Control plane managed, data plane on your infrastructure
- **📦 Modern Go Structure** - Clean packages, dependency injection, structured logging  
- **🔐 Enterprise Security** - Multi-tenant data isolation, comprehensive validation
- **⚡ Production Ready** - Graceful shutdown, health checks, proper error handling
- **☁️ Cloud Native** - Auto-scaling, containerized, environment-driven configuration

## 📚 **Next Steps**

### Infrastructure as Code

- **🏗️ Terraform** — Automate GCP infrastructure (Cloud Run, Secret Manager, IAM)
  - See: [Google Cloud Run Terraform](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/cloud_run_service)
  
- **📦 Kong decK** — Manage Kong configuration declaratively via YAML
  - Export: `deck gateway dump --konnect-token $TOKEN --konnect-control-plane-name kong-hybrid-rate-limit-demo`
  - Apply: `deck gateway sync kong.yaml --konnect-token $TOKEN`
  - See: [decK Documentation](https://docs.konghq.com/deck/latest/)

### GCP Security Hardening

- **🛡️ Private Ingress** — Restrict Go API to internal traffic only (Kong → API)
  ```bash
  gcloud run services update tier-demo-api --ingress=internal --region=us-east1
  ```
  
- **🔒 VPC Connector** — Route Kong → API traffic through private VPC
  - See: [Serverless VPC Access](https://cloud.google.com/vpc/docs/configure-serverless-vpc-access)

- **🚫 Cloud Armor** — Add WAF/DDoS protection in front of Kong Dataplane
  - See: [Cloud Armor with Cloud Run](https://cloud.google.com/armor/docs/integrating-cloud-armor)

- **🔐 IAM & Service Accounts** — Use dedicated service accounts with least-privilege

### Kong Enhancements

- **📊 Analytics** — Enable Kong Vitals in Konnect for traffic insights
- **📝 Dev Portal** — Publish API documentation for consumers
- **🔌 More Plugins** — Add request validation, response transformation, caching
- **👥 Consumer Groups** — Organize consumers into tiers for easier management

### Production Readiness

- **🔄 CI/CD Pipeline** — Automate deployments with GitHub Actions or Cloud Build
- **📈 Monitoring** — Integrate with Cloud Monitoring, Datadog, or Prometheus
- **🌐 Custom Domain** — Add SSL certificate and custom domain to Kong Dataplane
- **🔁 Multi-Region** — Deploy dataplanes in multiple regions for HA

---
