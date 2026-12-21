#!/usr/bin/env bash
# Stage 2 plan for Envoy Gateway, cert-manager, Argo CD and monitoring.
# Run this AFTER Stage 1 completes successfully
# Prerequisites: Stage 1 outputs, kubectl configured for the cluster

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "========================================="
echo "FinGuard-EKS Stage 2: Kubernetes Platform"
echo "========================================="
echo ""

# Check if tfvars file exists
if [[ ! -f terraform.tfvars && ! -f terraform.tfvars.json ]]; then
  echo "Generate terraform.tfvars.json from Stage 1 or fill in terraform.tfvars from the example."
  echo "See docs/DEPLOYMENT.md before planning."
  exit 1
fi

# Check Terraform version
TF_VERSION=$(terraform version -json | jq -r '.terraform_version')
echo "Terraform version: $TF_VERSION"

# Initialize
echo ""
echo "--- Initializing Stage 2 ---"
terraform init

# Validate
echo ""
echo "--- Validating Stage 2 ---"
terraform validate

# Format check
echo ""
echo "--- Checking formatting ---"
terraform fmt -check -recursive

# Plan after CRD bootstrap and Grafana Secret creation. See docs/DEPLOYMENT.md.
echo ""
echo "--- Planning Stage 2 ---"
terraform plan -out=tfplan-stage2

echo ""
echo "========================================="
echo "Stage 2 plan complete."
echo "Review the plan above, then run:"
echo "  terraform apply tfplan-stage2"
echo "========================================="
