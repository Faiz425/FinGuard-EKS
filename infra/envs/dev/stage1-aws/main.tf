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
  description = "CIDR blocks allowed to access the EKS cluster public API endpoint. Provide your current public IP as a /32 (e.g., ['203.0.113.42/32']). REQUIRED - no default to prevent unrestricted access."
  type        = list(string)
}

# ─── VPC Module ───
module "vpc" {
  source                          = "../../../modules/vpc"
  project_name                    = "finguard"
  environment                     = "dev"
  eks_cluster_public_access_cidrs = var.cluster_public_access_cidrs
}

# ─── EKS Module ───
module "eks" {
  source                        = "../../../modules/eks"
  cluster_name                  = "finguard-dev"
  cluster_version               = "1.31"
  vpc_id                        = module.vpc.vpc_id
  private_subnet_ids            = module.vpc.private_subnet_ids
  public_subnet_ids             = module.vpc.public_subnet_ids
  security_group_eks_cluster_id = module.vpc.security_group_eks_cluster_id
  security_group_eks_nodes_id   = module.vpc.security_group_eks_nodes_id
  node_capacity_type            = var.node_capacity_type
  node_instance_types           = ["t3.medium"]
  node_min_size                 = 1
  node_max_size                 = 2
  node_desired_size             = 1
  project_name                  = "finguard"
  environment                   = "dev"
  cluster_public_access_cidrs   = var.cluster_public_access_cidrs
}

# ─── IAM Module (IRSA roles) ───
module "iam" {
  source                  = "../../../modules/iam"
  cluster_name            = module.eks.cluster_id
  cluster_oidc_issuer_url = module.eks.cluster_oidc_issuer_url
  project_name            = "finguard"
  environment             = "dev"
  vpc_id                  = module.vpc.vpc_id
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

# ─── EBS CSI Driver Addon (depends on both EKS cluster and IAM IRSA role) ───
# This breaks the EKS ↔ IAM dependency cycle by creating the addon at root level
resource "aws_eks_addon" "ebs_csi_driver" {
  cluster_name  = module.eks.cluster_id
  addon_name    = "aws-ebs-csi-driver"
  addon_version = "v1.31.0-eksbuild.1"

  service_account_role_arn = module.iam.ebs_csi_driver_role_arn

  configuration_values = jsonencode({
    serviceAccount = {
      create = false
      name   = "ebs-csi-controller-sa"
    }
  })

  tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  depends_on = [module.eks, module.iam]
}

# ─── EKS Access Entry for GitHub Actions Deploy Role ───
# This allows the bootstrap-managed deploy role to authenticate to the cluster
# and perform Kubernetes operations via kubectl/helm.
# Created at root level to break EKS ↔ IAM dependency cycle.
resource "aws_eks_access_entry" "github_actions_deploy" {
  cluster_name  = module.eks.cluster_id
  principal_arn = module.iam.github_actions_eks_deploy_role_arn
  type          = "STANDARD"

  tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  depends_on = [module.eks, module.iam]
}

# ─── EKS Access Policy Association for Deploy Role ───
# Grant namespace-scoped Kubernetes permissions for deployment operations.
# Uses AmazonEKSClusterAdminPolicy with namespace scope to restrict to required namespaces.
# - finguard: Application namespace (created by ArgoCD syncOptions: CreateNamespace=true)
# - argocd: ArgoCD namespace (for reading Application status in post-deploy verification)
resource "aws_eks_access_policy_association" "github_actions_deploy_admin" {
  cluster_name  = module.eks.cluster_id
  principal_arn = module.iam.github_actions_eks_deploy_role_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type       = "namespace"
    namespaces = ["finguard", "argocd"]
  }

  depends_on = [aws_eks_access_entry.github_actions_deploy]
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
output "nginx_ingress_role_arn" {
  description = "NGINX Ingress IRSA role ARN"
  value       = module.iam.nginx_ingress_role_arn
}

output "prometheus_role_arn" {
  description = "Prometheus IRSA role ARN"
  value       = module.iam.prometheus_role_arn
}

output "grafana_role_arn" {
  description = "Grafana IRSA role ARN"
  value       = module.iam.grafana_role_arn
}

output "cert_manager_role_arn" {
  description = "CertManager IRSA role ARN"
  value       = module.iam.cert_manager_role_arn
}

output "external_dns_role_arn" {
  description = "ExternalDNS IRSA role ARN"
  value       = module.iam.external_dns_role_arn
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