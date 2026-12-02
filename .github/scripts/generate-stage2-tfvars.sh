#!/usr/bin/env bash
# Generate Stage 2 inputs from remote state; never copy CA strings by hand.
set -euo pipefail
umask 077
ENVIRONMENT="${1:-dev}"
OUTPUT_FILE="${2:-/tmp/stage2-generated.tfvars.json}"
ROOT="$(git rev-parse --show-toplevel)"
: "${GRAFANA_ADMIN_PASSWORD:?GRAFANA_ADMIN_PASSWORD is required}"
export GRAFANA_ADMIN_PASSWORD
terraform -chdir="$ROOT/infra/envs/$ENVIRONMENT/stage1-aws" init -input=false
terraform -chdir="$ROOT/infra/envs/$ENVIRONMENT/stage1-aws" output -json | jq -e '
  with_entries(select(.key | IN("vpc_id","private_subnet_ids","public_subnet_ids","cluster_name","cluster_oidc_issuer_url","nginx_ingress_role_arn","prometheus_role_arn","grafana_role_arn","cert_manager_role_arn","external_dns_role_arn")))
  | map_values(.value)
  | if length != 10 or any(.[]; . == null or . == "") then error("Missing Stage 1 outputs") else . end
  | .grafana_admin_password = env.GRAFANA_ADMIN_PASSWORD
' > "$OUTPUT_FILE"
echo "Generated Stage 2 inputs (values not printed)."
