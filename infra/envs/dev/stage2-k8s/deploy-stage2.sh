#!/usr/bin/env bash
# Stage 2 Deployment: Kubernetes Platform (NGINX, CertManager, ArgoCD, Monitoring, etc.)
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
if [[ ! -f "terraform.tfvars" ]]; then
  echo "ERROR: terraform.tfvars not found!"
  echo "Copy terraform.tfvars.example to terraform.tfvars and fill in values from Stage 1 outputs:"
  echo "  cp terraform.tfvars.example terraform.tfvars"
  echo "  # Then edit terraform.tfvars with actual values"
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

# Plan
echo ""
echo "--- Planning Stage 2 ---"
terraform plan -out=tfplan-stage2

echo ""
echo "========================================="
echo "Stage 2 plan complete."
echo "Review the plan above, then run:"
echo "  terraform apply tfplan-stage2"
echo "========================================="