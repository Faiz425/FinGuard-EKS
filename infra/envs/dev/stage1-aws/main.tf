terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket       = "finguard-terraform-state-113462084471"
    key          = "envs/dev/stage1-aws/terraform.tfstate"
    region       = "eu-west-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-west-2"
}

variable "node_capacity_type" {
  description = "EKS node group capacity type: ON_DEMAND or SPOT"
  type        = string
  default     = "ON_DEMAND"
}

variable "cluster_public_access_cidrs" {
  description = "Operator and runner IPv4 CIDRs, or [] for a private-only EKS API."
  type        = list(string)
  validation {
    condition     = alltrue([for cidr in var.cluster_public_access_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) > 0, false)])
    error_message = "Use valid IPv4 CIDRs narrower than /0."
  }
}

variable "cluster_version" {
  description = "EKS Kubernetes minor version. Upgrade existing clusters one minor at a time."
  type        = string
  default     = "1.36"
}

module "vpc" {
  source             = "../../../modules/vpc"
  project_name       = "finguard"
  environment        = "dev"
  enable_nat_gateway = true
  vpc_endpoints      = ["s3"]
}

# ─── EKS Module ───
module "eks" {
  source                        = "../../../modules/eks"
  cluster_name                  = "finguard-dev"
  cluster_version               = var.cluster_version
  vpc_id                        = module.vpc.vpc_id
  private_subnet_ids            = module.vpc.private_subnet_ids
  security_group_eks_cluster_id = module.vpc.security_group_eks_cluster_id
  node_capacity_type            = var.node_capacity_type
  node_instance_types           = ["t3.medium"]
  node_min_size                 = 0
  node_max_size                 = 3
  node_desired_size             = 2
  project_name                  = "finguard"
  environment                   = "dev"
  cluster_public_access_cidrs   = var.cluster_public_access_cidrs
}

# ─── IAM Module (IRSA roles) ───
module "iam" {
  source                  = "../../../modules/iam"
  cluster_oidc_issuer_url = module.eks.cluster_oidc_issuer_url
  project_name            = "finguard"
  environment             = "dev"
}

# ─── ECR Module ───
module "ecr" {
  source       = "../../../modules/ecr"
  project_name = "finguard"
  environment  = "dev"
  repositories = {
    "app" = {
      image_tag_mutability = "MUTABLE"
      scan_on_push         = true
    }
  }
}

resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = module.eks.cluster_id
  addon_name                  = "vpc-cni"
  addon_version               = "v1.23.2-eksbuild.12"
  service_account_role_arn    = module.iam.vpc_cni_role_arn
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"
  configuration_values        = jsonencode({ enableNetworkPolicy = "true" })
}

moved {
  from = module.eks.aws_eks_addon.vpc_cni
  to   = aws_eks_addon.vpc_cni
}

data "aws_eks_addon_version" "ebs" {
  addon_name         = "aws-ebs-csi-driver"
  kubernetes_version = var.cluster_version
  most_recent        = false
}

resource "aws_eks_addon" "ebs_csi_driver" {
  cluster_name             = module.eks.cluster_id
  addon_name               = "aws-ebs-csi-driver"
  addon_version            = data.aws_eks_addon_version.ebs.version
  service_account_role_arn = module.iam.ebs_csi_driver_role_arn
}

resource "aws_eks_access_entry" "github_actions_deploy" {
  cluster_name      = module.eks.cluster_id
  principal_arn     = module.iam.github_actions_eks_deploy_role_arn
  type              = "STANDARD"
  kubernetes_groups = ["finguard:release-verifiers"]

  tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  depends_on = [module.eks, module.iam]
}

resource "aws_eks_access_entry" "github_actions_tf_plan" {
  cluster_name  = module.eks.cluster_id
  principal_arn = module.iam.github_actions_tf_plan_role_arn
  type          = "STANDARD"

  tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  depends_on = [module.eks, module.iam]
}

# ─── EKS Access Policy Association for Terraform Plan Role ───
# Grant read-only Kubernetes permissions for Terraform plan operations.
# Uses AmazonEKSViewPolicy with cluster scope for drift detection across all namespaces.
# This is least-privilege: read-only, no write permissions.
resource "aws_eks_access_policy_association" "github_actions_tf_plan_view" {
  cluster_name  = module.eks.cluster_id
  principal_arn = module.iam.github_actions_tf_plan_role_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.github_actions_tf_plan]
}

# ─── EKS Access Entry for GitHub Actions Terraform Apply Role ───
# This allows the bootstrap-managed tf-apply role to authenticate to the cluster
# and perform Kubernetes operations during Terraform apply (resource creation).
# Created at root level to break EKS ↔ IAM dependency cycle.
resource "aws_eks_access_entry" "github_actions_tf_apply" {
  cluster_name  = module.eks.cluster_id
  principal_arn = module.iam.github_actions_tf_apply_role_arn
  type          = "STANDARD"

  tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  depends_on = [module.eks, module.iam]
}

# ─── EKS Access Policy Association for Terraform Apply Role ───
# Grant Kubernetes admin permissions for Terraform apply operations across
# all Stage 2 target namespaces (argocd, cert-manager, external-dns,
# envoy-gateway-system, monitoring) and cluster-scoped resources (namespaces, CRDs).
# Uses AmazonEKSClusterAdminPolicy with cluster scope for the dedicated
# Terraform apply role.
resource "aws_eks_access_policy_association" "github_actions_tf_apply_admin" {
  cluster_name  = module.eks.cluster_id
  principal_arn = module.iam.github_actions_tf_apply_role_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.github_actions_tf_apply]
}

# Cluster-scoped privileges are needed to uninstall the platform CRDs and namespaces.
resource "aws_eks_access_entry" "github_actions_tf_destroy" {
  cluster_name  = module.eks.cluster_id
  principal_arn = module.iam.github_actions_tf_destroy_role_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "github_actions_tf_destroy_admin" {
  cluster_name  = module.eks.cluster_id
  principal_arn = aws_eks_access_entry.github_actions_tf_destroy.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }
}

# ─── Outputs for Stage 2 consumption ───
output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "private_subnet_ids" {
  description = "Private subnet IDs"
  value       = module.vpc.private_subnet_ids
}

output "public_subnet_ids" {
  description = "Public subnet IDs"
  value       = module.vpc.public_subnet_ids
}

output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_id
}

output "cluster_endpoint" {
  description = "EKS cluster endpoint"
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "EKS cluster CA certificate (base64 encoded)"
  value       = module.eks.cluster_certificate_authority_data
  sensitive   = true
}

output "cluster_oidc_issuer_url" {
  description = "EKS cluster OIDC issuer URL"
  value       = module.eks.cluster_oidc_issuer_url
}

# IRSA Role ARNs
output "external_dns_role_arn" {
  description = "ExternalDNS IRSA role ARN"
  value       = module.iam.external_dns_role_arn
}

variable "operator_role_arn" {
  description = "Optional IAM operator role for bootstrap and administration. CI has separate EKS access entries."
  type        = string
  default     = ""
}

resource "aws_eks_access_entry" "operator" {
  count         = var.operator_role_arn == "" ? 0 : 1
  cluster_name  = module.eks.cluster_id
  principal_arn = var.operator_role_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "operator" {
  count         = var.operator_role_arn == "" ? 0 : 1
  cluster_name  = module.eks.cluster_id
  principal_arn = aws_eks_access_entry.operator[0].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }
}

# GitHub Actions OIDC Role ARNs
output "github_actions_tf_plan_role_arn" {
  description = "GitHub Actions role ARN for Terraform plan"
  value       = module.iam.github_actions_tf_plan_role_arn
}

output "github_actions_tf_apply_role_arn" {
  description = "GitHub Actions role ARN for Terraform apply"
  value       = module.iam.github_actions_tf_apply_role_arn
}

output "github_actions_tf_destroy_role_arn" {
  description = "GitHub Actions role ARN for Terraform destroy"
  value       = module.iam.github_actions_tf_destroy_role_arn
}

output "github_actions_ecr_push_role_arn" {
  description = "GitHub Actions role ARN for ECR push"
  value       = module.iam.github_actions_ecr_push_role_arn
}

output "github_actions_eks_deploy_role_arn" {
  description = "GitHub Actions role ARN for EKS deploy"
  value       = module.iam.github_actions_eks_deploy_role_arn
}
output "load_balancer_controller_role_arn" {
  description = "AWS Load Balancer Controller IRSA role ARN"
  value       = module.iam.load_balancer_controller_role_arn
}
