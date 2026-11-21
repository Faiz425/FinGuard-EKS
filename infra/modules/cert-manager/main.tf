# CertManager Module - TLS Certificate Management
# Usage: module "cert_manager" { source = "../../modules/cert-manager" ... }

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
  cluster_ca_certificate = base64decode(var.cluster_ca_certificate)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name]
  }
}

provider "helm" {
  kubernetes {
    host                   = var.cluster_endpoint
    cluster_ca_certificate = base64decode(var.cluster_ca_certificate)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", var.cluster_name]
    }
  }
}

# ─── Namespace ───
resource "kubernetes_namespace" "cert_manager" {
  metadata {
    name = var.namespace
    labels = {
      name = var.namespace
    }
  }
}

# ─── ServiceAccount with IRSA Annotation ───
resource "kubernetes_service_account" "cert_manager" {
  metadata {
    name      = "cert-manager"
    namespace = var.namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = var.cert_manager_role_arn
    }
  }
}

# ─── CertManager Helm Release ───
resource "helm_release" "cert_manager" {
  name       = "cert-manager"
  repository = "https://charts.jetstack.io"
  chart      = "cert-manager"
  version    = var.chart_version
  namespace  = var.namespace

  timeout         = 300
  wait_for_jobs   = true
  cleanup_on_fail = true
  atomic          = true
  reuse_values    = true
  skip_crds       = false # CertManager requires CRDs

  # Use pre-created ServiceAccount with IRSA
  set {
    name  = "serviceAccount.name"
    value = "cert-manager"
  }
  set {
    name  = "serviceAccount.create"
    value = "false"
  }

  # Install CRDs (required for CertManager)
  set {
    name  = "installCRDs"
    value = "true"
  }

  # Resource limits for dev
  set {
    name  = "resources.limits.cpu"
    value = "200m"
  }
  set {
    name  = "resources.limits.memory"
    value = "256Mi"
  }
  set {
    name  = "resources.requests.cpu"
    value = "100m"
  }
  set {
    name  = "resources.requests.memory"
    value = "128Mi"
  }

  # Use ECR mirror for images to avoid Docker Hub/quay.io rate limits
  set {
    name  = "image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/jetstack/cert-manager-controller"
  }
  set {
    name  = "image.tag"
    value = "v1.16.1"
  }
  set {
    name  = "webhook.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/jetstack/cert-manager-webhook"
  }
  set {
    name  = "webhook.image.tag"
    value = "v1.16.1"
  }
  set {
    name  = "cainjector.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/jetstack/cert-manager-cainjector"
  }
  set {
    name  = "cainjector.image.tag"
    value = "v1.16.1"
  }

  depends_on = [kubernetes_namespace.cert_manager, kubernetes_service_account.cert_manager]
}

# ─── Self-Signed ClusterIssuer (for dev without public domain) ───
resource "kubernetes_manifest" "selfsigned_clusterissuer" {
  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "selfsigned-issuer"
    }
    spec = {
      selfSigned = {}
    }
  }
  depends_on = [helm_release.cert_manager]
}

# ─── CA ClusterIssuer (for dev - creates CA cert in cluster) ───
resource "kubernetes_manifest" "ca_clusterissuer" {
  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "ca-issuer"
    }
    spec = {
      ca = {
        secretName = "ca-issuer-secret"
      }
    }
  }
  depends_on = [helm_release.cert_manager]
}

# ─── CA Certificate Secret ───
resource "kubernetes_manifest" "ca_secret" {
  manifest = {
    apiVersion = "v1"
    kind       = "Secret"
    metadata = {
      name      = "ca-issuer-secret"
      namespace = var.namespace
    }
    type = "kubernetes.io/tls"
    data = {
      # Self-signed CA cert/key generated via openssl in CI or manually
      # For now, placeholder - will be populated by CertManager on first run
      "tls.crt" = ""
      "tls.key" = ""
    }
  }
  depends_on = [helm_release.cert_manager]
}