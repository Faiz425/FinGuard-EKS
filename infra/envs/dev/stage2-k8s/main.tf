terraform {
  required_version = ">= 1.0"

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
    time = {
      source  = "hashicorp/time"
      version = "~> 0.9"
    }
  }

  backend "s3" {
    bucket  = "finguard-terraform-state-113462084471"
    key     = "envs/dev/stage2-k8s/terraform.tfstate"
    region  = "eu-west-2"
    encrypt = true
  }
}

provider "aws" {
  region = "eu-west-2"
}

# Always obtain the active cluster endpoint and CA directly from AWS.
data "aws_eks_cluster" "current" {
  name = var.cluster_name
}

# Stage 1 outputs (imported via terraform_remote_state or passed as variables)
# For now, we use variables that must be set from Stage 1 outputs
variable "cluster_name" {
  description = "EKS cluster name from Stage 1"
  type        = string
}

variable "cluster_endpoint" {
  description = "Legacy Stage 1 input; live EKS metadata is authoritative"
  type        = string
  default     = null
}

variable "cluster_certificate_authority_data" {
  description = "Legacy Stage 1 input; live EKS metadata is authoritative"
  type        = string
  default     = null
}

variable "ca_certificate_base64" {
  description = "Legacy Stage 1 input; live EKS metadata is authoritative"
  type        = string
  default     = null
}

variable "cluster_oidc_issuer_url" {
  description = "EKS cluster OIDC issuer URL from Stage 1"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID from Stage 1"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs from Stage 1"
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "Public subnet IDs from Stage 1"
  type        = list(string)
}

# IRSA Role ARNs
variable "nginx_ingress_role_arn" {
  description = "NGINX Ingress IRSA role ARN"
  type        = string
}

variable "prometheus_role_arn" {
  description = "Prometheus IRSA role ARN"
  type        = string
}

variable "grafana_role_arn" {
  description = "Grafana IRSA role ARN"
  type        = string
}

variable "cert_manager_role_arn" {
  description = "CertManager IRSA role ARN"
  type        = string
}

variable "external_dns_role_arn" {
  description = "ExternalDNS IRSA role ARN"
  type        = string
}

variable "grafana_admin_password" {
  description = "Grafana admin password (sensitive)"
  type        = string
  sensitive   = true
}

# ─── Kubernetes provider (configured from Stage 1 outputs) ───
provider "kubernetes" {
  host                   = data.aws_eks_cluster.current.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.current.certificate_authority[0].data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", "eu-west-2"]
  }
}

# ─── Helm provider (configured from Stage 1 outputs) ───
provider "helm" {
  kubernetes {
    host                   = data.aws_eks_cluster.current.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.current.certificate_authority[0].data)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", "eu-west-2"]
    }
  }
}

# ─── NGINX Ingress Controller (Community NGINX, not ALB) ───
module "nginx_ingress_controller" {
  source        = "../../../modules/nginx-ingress-controller"
  project_name  = "finguard"
  environment   = "dev"
  namespace     = "ingress-nginx"
  chart_version = "4.11.3"
  replica_count = 1
}

# ─── CertManager Module ───
module "cert_manager" {
  source           = "../../../modules/cert-manager"
  cluster_name     = var.cluster_name
  cluster_endpoint = data.aws_eks_cluster.current.endpoint
  ca_certificate_base64  = data.aws_eks_cluster.current.certificate_authority[0].data
  cert_manager_role_arn = var.cert_manager_role_arn
  prometheus_role_arn   = var.prometheus_role_arn
  grafana_role_arn      = var.grafana_role_arn
  project_name          = "finguard"
  environment           = "dev"
  namespace             = "cert-manager"
  chart_version         = "v1.16.1"
}

# ─── ExternalDNS Module ───
module "external_dns" {
  source           = "../../../modules/external-dns"
  cluster_name     = var.cluster_name
  cluster_endpoint = data.aws_eks_cluster.current.endpoint
  ca_certificate_base64  = data.aws_eks_cluster.current.certificate_authority[0].data
  external_dns_role_arn = var.external_dns_role_arn
  vpc_id                = var.vpc_id
  project_name          = "finguard"
  environment           = "dev"
  namespace             = "external-dns"
  chart_version         = "1.15.0"
  # Use private hosted zone for dev (no public domain cost)
  domain_filter = "finguard.local"
  txt_owner_id  = "finguard-dev"
}

# ─── ArgoCD Module ───
module "argocd" {
  source           = "../../../modules/argocd"
  cluster_name     = var.cluster_name
  cluster_endpoint = data.aws_eks_cluster.current.endpoint
  ca_certificate_base64  = data.aws_eks_cluster.current.certificate_authority[0].data
  project_name  = "finguard"
  environment   = "dev"
  namespace     = "argocd"
  chart_version = "7.7.12"
  # Public repo - no credentials needed for GitOps
  repo_url  = "https://github.com/Faiz425/FinGuard-EKS"
  repo_path = "deploy/argocd/applications"
}

# ─── Monitoring Module ───
module "monitoring" {
  source           = "../../../modules/monitoring"
  cluster_name     = var.cluster_name
  cluster_endpoint = data.aws_eks_cluster.current.endpoint
  ca_certificate_base64  = data.aws_eks_cluster.current.certificate_authority[0].data
  prometheus_role_arn = var.prometheus_role_arn
  grafana_role_arn    = var.grafana_role_arn
  project_name        = "finguard"
  environment         = "dev"
  namespace           = "monitoring"
  # kube-prometheus-stack version (includes Prometheus, Grafana, AlertManager, node-exporter, kube-state-metrics)
  chart_version          = "67.0.0"
  retention_days         = "15d"
  storage_size           = "10Gi"
  grafana_admin_password = var.grafana_admin_password
  storage_class_name     = "gp3" # AWS EKS default StorageClass (gp2 deprecated)

  # No implicit dependency on nginx_ingress - monitoring is independent
}
