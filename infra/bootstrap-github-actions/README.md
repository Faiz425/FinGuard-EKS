# GitHub Actions OIDC Bootstrap

This directory contains a minimal Terraform configuration to create the 5 GitHub Actions IAM roles required for the CI/CD pipelines **before** the main infrastructure is deployed.

## Why This Exists

The main Terraform configuration (`infra/envs/dev/main.tf`) creates the EKS cluster and IAM roles (including GitHub Actions roles) in a single apply. However, the GitHub Actions workflows need these IAM roles to exist **before** they can run Terraform.

This creates a chicken-and-egg problem:
1. GitHub Actions needs IAM roles to authenticate to AWS
2. IAM roles are created by Terraform
3. Terraform runs in GitHub Actions

## Solution

Run this bootstrap configuration **once** (locally or via a manual workflow) to create:
- GitHub OIDC Provider (`token.actions.githubusercontent.com`)
- 5 GitHub Actions IAM roles with correct trust policies

After bootstrap, the main pipelines can run and manage the full infrastructure.

## Prerequisites

- AWS CLI configured with permissions to create IAM roles and OIDC providers
- Target AWS account: `113462084471`
- Target region: `eu-west-2`
- S3 state bucket: `finguard-terraform-state-113462084471` (must exist)
- DynamoDB lock table: `terraform-locks` (must exist)

## Usage

```bash
cd infra/bootstrap-github-actions
terraform init
terraform plan
terraform apply
```

## Roles Created

| Role Name | Purpose |
|-----------|---------|
| `finguard-dev-github-actions-tf-plan` | Terraform plan (read-only) |
| `finguard-dev-github-actions-tf-apply` | Terraform apply (full access) |
| `finguard-dev-github-actions-tf-destroy` | Terraform destroy (full access) |
| `finguard-dev-github-actions-ecr-push` | Docker image push to ECR |
| `finguard-dev-github-actions-eks-deploy` | EKS kubectl/helm deployments |

## Trust Policy

All roles use the same trust policy:
- **Provider**: `token.actions.githubusercontent.com`
- **Subject**: `repo:Faiz425/FinGuard-EKS:*` (any branch/tag/workflow in the repo)
- **Audience**: `sts.amazonaws.com` (matches workflow `audience` setting)

## GitHub Environment Protection

The `tf-apply` and `tf-destroy` roles are used by workflows that require manual approval via GitHub Environments (`dev`). This adds an extra layer of protection beyond the OIDC trust policy.

## After Bootstrap

Once applied, the main pipeline (`.github/workflows/pipeline1-terraform.yaml`) can run successfully. The workflow uses hardcoded role ARNs that match the names created here.

## State Management

This bootstrap uses a **separate state file** (`bootstrap-github-actions/terraform.tfstate`) in the same S3 bucket, so it doesn't interfere with the main infrastructure state.