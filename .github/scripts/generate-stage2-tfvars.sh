#!/usr/bin/env bash
# Generate Stage 2 tfvars from Stage 1 remote state outputs
# Usage: ./generate-stage2-tfvars.sh <environment> <output-file>
# Environment: dev (default)
# Output file: path to write tfvars (default: /tmp/stage2-generated.tfvars.json)

set -euo pipefail

ENVIRONMENT="${1:-dev}"
OUTPUT_FILE="${2:-/tmp/stage2-generated.tfvars.json}"

STAGE1_DIR="infra/envs/${ENVIRONMENT}/stage1-aws"

echo "Generating Stage 2 tfvars for environment: ${ENVIRONMENT}"
echo "Stage 1 directory: ${STAGE1_DIR}"
echo "Output file: ${OUTPUT_FILE}"

# Initialize Stage 1 backend to read outputs from remote state
cd "${STAGE1_DIR}"
terraform init

# Restrict access to the generated file, which includes the Grafana password.
umask 077
: "${GRAFANA_ADMIN_PASSWORD:?Configure the GRAFANA_ADMIN_PASSWORD environment secret}"
terraform output -json | jq '
  with_entries(select(.key | IN(
    "vpc_id", "private_subnet_ids", "public_subnet_ids", "cluster_name",
    "cluster_endpoint", "cluster_certificate_authority_data", "cluster_oidc_issuer_url",
    "nginx_ingress_role_arn", "prometheus_role_arn", "grafana_role_arn",
    "cert_manager_role_arn", "external_dns_role_arn"
  )) | .value = .value.value)
  | .grafana_admin_password = env.GRAFANA_ADMIN_PASSWORD
' > "$OUTPUT_FILE"
echo "Generated Stage 2 inputs."
