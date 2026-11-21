#!/usr/bin/env bash
# Stage 1 Deployment: AWS Infrastructure (VPC, EKS, IAM, ECR)
# Run this first to create the EKS cluster and all AWS resources
# Prerequisites: AWS credentials configured, Terraform >= 1.10

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "========================================="
echo "FinGuard-EKS Stage 1: AWS Infrastructure"
echo "========================================="
echo ""

# Check Terraform version
TF_VERSION=$(terraform version -json | jq -r '.terraform_version')
echo "Terraform version: $TF_VERSION"

# Initialize
echo ""
echo "--- Initializing Stage 1 ---"
terraform init

# Validate
echo ""
echo "--- Validating Stage 1 ---"
terraform validate

# Format check
echo ""
echo "--- Checking formatting ---"
terraform fmt -check -recursive

# Plan
echo ""
echo "--- Planning Stage 1 ---"
terraform plan -out=tfplan-stage1

echo ""
echo "========================================="
echo "Stage 1 plan complete."
echo "Review the plan above, then run:"
echo "  terraform apply tfplan-stage1"
echo ""
echo "After Stage 1 completes, run Stage 2:"
echo "  cd ../stage2-k8s && ./deploy-stage2.sh"
echo "========================================="