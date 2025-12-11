# Kong Cluster Certificates

This directory contains Kong cluster certificates required for the hybrid data plane deployment.

## Required Files

Place the following certificate files in this directory:

- `kong-cluster.crt` - Kong cluster certificate
- `kong-cluster-key.pem` - Kong cluster private key

## How to Obtain Certificates

### From Kong Konnect UI

1. Log in to Kong Konnect: https://cloud.konghq.com
2. Click **Gateway Manager** in the left sidebar
3. Click your control plane (e.g., `kong-hybrid-rate-limit-demo`)
4. Click **Data Plane Nodes** in the left sidebar
5. Click **Configure data plane** (or **New Data Plane Node**)
6. **Select Platform:** Choose **Linux (Docker)**
7. Click **Generate Certificate** button (right side of the command box)
8. **Copy the entire Docker command**

### Extract Certificates from Docker Command

The Konnect UI embeds certificates directly in the Docker command. Look for:

- `KONG_CLUSTER_CERT=-----BEGIN CERTIFICATE-----...-----END CERTIFICATE-----`
- `KONG_CLUSTER_CERT_KEY=-----BEGIN PRIVATE KEY-----...-----END PRIVATE KEY-----`

Save them to this directory:

```bash
# Create certificate file
cat > kong-cluster.crt << 'EOF'
-----BEGIN CERTIFICATE-----
... (paste your certificate content) ...
-----END CERTIFICATE-----
EOF

# Create private key file
cat > kong-cluster-key.pem << 'EOF'
-----BEGIN PRIVATE KEY-----
... (paste your key content) ...
-----END PRIVATE KEY-----
EOF
```

### Also Note the Konnect Endpoints

From the same Docker command, note these values for deployment:

```bash
KONG_CLUSTER_CONTROL_PLANE=YOUR_ID.us.cp.konghq.com:443
KONG_CLUSTER_SERVER_NAME=YOUR_ID.us.cp.konghq.com
KONG_CLUSTER_TELEMETRY_ENDPOINT=YOUR_ID.us.tp.konghq.com:443
KONG_CLUSTER_TELEMETRY_SERVER_NAME=YOUR_ID.us.tp.konghq.com
```

## File Format

Both files should be in PEM format:

**kong-cluster.crt** should start with:
```
-----BEGIN CERTIFICATE-----
```

**kong-cluster-key.pem** should start with:
```
-----BEGIN PRIVATE KEY-----
```

## Security Notice

**IMPORTANT:** These certificate files are gitignored and should NOT be committed to version control.

- The certificates in this directory are for demo/development purposes only
- Do not share these certificates publicly
- For production deployments, use Kong Konnect's certificate management
- Consider using GCP Secret Manager for production (already configured in the deployment script)

## Using in Deployment

The deployment script `scripts/deploy-kong-dataplane.sh` will automatically load these certificates when deploying the Kong data plane to Google Cloud Run.

