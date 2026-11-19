terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.10"
    }
  }

  backend "s3" {
    bucket       = "finguard-terraform-state-113462084471"
    key          = "envs/dev/terraform.tfstate"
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

# ─── Kubernetes provider (configured after EKS cluster exists) ───
provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_id]
  }
}

# ─── Helm provider (configured after EKS cluster exists) ───
provider "helm" {
  kubernetes {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_id]
    }
  }
}

# ─── VPC Module ───
module "vpc" {
  source       = "../../modules/vpc"
  project_name = "finguard"
  environment  = "dev"
}

# ─── EKS Module ───
module "eks" {
  source                        = "../../modules/eks"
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
}

# ─── IAM Module (IRSA roles) ───
module "iam" {
  source                  = "../../modules/iam"
  cluster_name            = module.eks.cluster_id
  cluster_oidc_issuer_url = module.eks.cluster_oidc_issuer_url
  project_name            = "finguard"
  environment             = "dev"
  vpc_id                  = module.vpc.vpc_id
}

# ─── ECR Module ───
module "ecr" {
  source       = "../../modules/ecr"
  project_name = "finguard"
  environment  = "dev"
  repositories = {
    "app" = {
      image_tag_mutability = "MUTABLE"
      scan_on_push         = true
    }
    "nginx" = {
      image_tag_mutability = "IMMUTABLE"
      scan_on_push         = true
    }
  }
}

# ─── Monitoring Module ───
module "monitoring" {
  source                 = "../../modules/monitoring"
  cluster_name           = module.eks.cluster_id
  cluster_endpoint       = module.eks.cluster_endpoint
  cluster_ca_certificate = module.eks.cluster_certificate_authority_data
  prometheus_role_arn    = module.iam.prometheus_role_arn
  grafana_role_arn       = module.iam.grafana_role_arn
  project_name           = "finguard"
  environment            = "dev"
  namespace              = "monitoring"
  prometheus_version     = "25.25.0"
  retention_days         = "15d"
  storage_size           = "10Gi"
}

# ─── NGINX Ingress (AWS Load Balancer Controller) ───
module "nginx_ingress" {
  source                 = "../../modules/nginx-ingress"
  cluster_name           = module.eks.cluster_id
  cluster_endpoint       = module.eks.cluster_endpoint
  cluster_ca_certificate = module.eks.cluster_certificate_authority_data
  nginx_ingress_role_arn = module.iam.nginx_ingress_role_arn
  vpc_id                 = module.vpc.vpc_id
  project_name           = "finguard"
  environment            = "dev"
  namespace              = "kube-system"
  chart_version          = "1.8.0"
  replica_count          = 1
}



# Outputs for other modules
output "vpc_id" {
  value = module.vpc.vpc_id
}

output "private_subnet_ids" {
  value = module.vpc.private_subnet_ids
}

output "public_subnet_ids" {
  value = module.vpc.public_subnet_ids
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "cluster_name" {
  value = module.eks.cluster_id
}

# GitHub Actions OIDC Role ARNs (for CI/CD pipelines)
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
