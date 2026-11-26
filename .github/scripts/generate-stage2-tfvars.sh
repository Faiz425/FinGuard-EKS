#!/usr/bin/env bash
# Generate Stage 2 tfvars from Stage 1 remote state outputs
# Usage: ./generate-stage2-tfvars.sh <environment> <output-file>
# Environment: dev (default)
# Output file: path to write tfvars (default: /tmp/stage2-generated.tfvars)

set -euo pipefail

ENVIRONMENT="${1:-dev}"
OUTPUT_FILE="${2:-/tmp/stage2-generated.tfvars}"

STAGE1_DIR="infra/envs/${ENVIRONMENT}/stage1-aws"

echo "Generating Stage 2 tfvars for environment: ${ENVIRONMENT}"
echo "Stage 1 directory: ${STAGE1_DIR}"
echo "Output file: ${OUTPUT_FILE}"

# Initialize Stage 1 backend to read outputs from remote state
cd "${STAGE1_DIR}"
terraform init

# Retrieve Stage 1 outputs as JSON (sensitive values included but not printed)
terraform output -json > /tmp/stage1-outputs.json

# Extract only the variables required by Stage 2
cat /tmp/stage1-outputs.json | jq -r '
  to_entries[] |
  select(.key | IN(
    "vpc_id",
    "private_subnet_ids",
    "public_subnet_ids",
    "cluster_name",
    "cluster_endpoint",
    "cluster_certificate_authority_data",
    "cluster_oidc_issuer_url",
    "nginx_ingress_role_arn",
    "prometheus_role_arn",
    "grafana_role_arn",
    "cert_manager_role_arn",
    "external_dns_role_arn"
  )) |
  "\(.key) = \(.value.value | @json)"
' > "${OUTPUT_FILE}"

# Grafana admin password from GitHub environment secret (not printed)
if [ -n "${GRAFANA_ADMIN_PASSWORD:-}" ]; then
  echo "grafana_admin_password = \"${GRAFANA_ADMIN_PASSWORD}\"" >> "${OUTPUT_FILE}"
else
  echo "::error::GRAFANA_ADMIN_PASSWORD secret not configured for environment '${ENVIRONMENT}'"
  exit 1
fi

echo "Generated Stage 2 tfvars (sensitive values omitted from log):"
cat "${OUTPUT_FILE}" | grep -v "_password\|certificate_authority_data"