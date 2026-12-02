variable "ca_certificate_base64" {
  description = "Base64 encoded CA certificate from EKS cluster"
  type        = string
}

# ExternalDNS Module - DNS Automation with Route 53
# Usage: module "external_dns" { source = "../../modules/external-dns" ... }

terraform {
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.10"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# ─── Providers (configured for EKS cluster) ───
provider "kubernetes" {
  host                   = var.cluster_endpoint
  cluster_ca_certificate = base64decode(var.ca_certificate_base64)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name]
  }
}

provider "helm" {
  kubernetes {
    host                   = var.cluster_endpoint
    cluster_ca_certificate = base64decode(var.ca_certificate_base64)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", var.cluster_name]
    }
  }
}

# ─── Namespace ───
resource "kubernetes_namespace" "external_dns" {
  metadata {
    name = var.namespace
    labels = {
      name = var.namespace
    }
  }
}

# ─── ServiceAccount with IRSA Annotation ───
resource "kubernetes_service_account" "external_dns" {
  metadata {
    name      = "external-dns"
    namespace = var.namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = var.external_dns_role_arn
    }
  }
}

# ─── ExternalDNS Helm Release ───
# Using official kubernetes-sigs/external-dns chart (more reliable than Bitnami)
resource "helm_release" "external_dns" {
  name       = "external-dns"
  repository = "https://kubernetes-sigs.github.io/external-dns/"
  chart      = "external-dns"
  version    = var.chart_version
  namespace  = var.namespace

  # Increased timeout: 20 minutes (1200s) with NO atomic rollback
  # Disable atomic to preserve resources on failure for debugging
  timeout         = 1200
  wait_for_jobs   = true
  atomic          = false
  cleanup_on_fail = false
  reuse_values    = true

  # Use pre-created ServiceAccount with IRSA
  set {
    name  = "serviceAccount.name"
    value = "external-dns"
  }
  set {
    name  = "serviceAccount.create"
    value = "false"
  }

  # ExternalDNS configuration
  set {
    name  = "provider"
    value = "aws"
  }
  set {
    name  = "domainFilter[0]"
    value = var.domain_filter
  }
  set {
    name  = "txtOwnerId"
    value = var.txt_owner_id
  }
  set {
    name  = "policy"
    value = "sync"
  }
  set {
    name  = "aws.region"
    value = "eu-west-2"
  }
  set {
    name  = "aws.zoneType"
    value = "private"
  }
  set {
    name  = "txtPrefix"
    value = ""
  }
  set {
    name  = "interval"
    value = "1m"
  }
  set {
    name  = "logLevel"
    value = "info"
  }
  set {
    name  = "sources[0]"
    value = "ingress"
  }
  set {
    name  = "sources[1]"
    value = "service"
  }

  # Resource limits for dev
  set {
    name  = "resources.limits.cpu"
    value = "100m"
  }
  set {
    name  = "resources.limits.memory"
    value = "100Mi"
  }
  set {
    name  = "resources.requests.cpu"
    value = "50m"
  }
  set {
    name  = "resources.requests.memory"
    value = "50Mi"
  }

  # Use official public images (registry.k8s.io)
  # Chart uses image.repository (not separate registry field)
  # Full path: registry.k8s.io/external-dns/external-dns
  set {
    name  = "image.repository"
    value = "registry.k8s.io/external-dns/external-dns"
  }
  set {
    name  = "image.tag"
    value = "v0.15.0"
  }

  depends_on = [kubernetes_namespace.external_dns, kubernetes_service_account.external_dns]
}

# ─── Private Hosted Zone for dev (no public domain cost) ───
resource "aws_route53_zone" "private" {
  count = var.create_private_zone ? 1 : 0

  name = var.domain_filter
  vpc {
    vpc_id = var.vpc_id
  }

  tags = merge(local.common_tags, {
    Name = "${var.project_name}-${var.environment}-private-zone"
  })

  # Checkov skips for private hosted zone (dev environment)
  # CKV2_AWS_38: DNSSEC signing only applies to PUBLIC hosted zones; this is a PRIVATE zone (finguard.local)
  # checkov:skip=CKV2_AWS_38:DNSSEC signing not applicable to private hosted zones; only public zones support DNSSEC
  # CKV2_AWS_39: Query logging not justified for dev private zone; adds cost with minimal operational benefit
  # checkov:skip=CKV2_AWS_39:Query logging not enabled for dev private hosted zone; cost optimization
}
