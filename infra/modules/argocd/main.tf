# ArgoCD Module - GitOps Continuous Delivery
# Usage: module "argocd" { source = "../../modules/argocd" ... }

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
    time = {
      source  = "hashicorp/time"
      version = "~> 0.9"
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
resource "kubernetes_namespace" "argocd" {
  metadata {
    name = var.namespace
    labels = {
      name = var.namespace
    }
  }
}

# ─── ArgoCD Helm Release ───
resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.chart_version
  namespace  = var.namespace

  timeout         = 600
  wait_for_jobs   = true
  cleanup_on_fail = true
  atomic          = true
  reuse_values    = true

  # ArgoCD configuration
  set {
    name  = "server.service.type"
    value = "ClusterIP"
  }
  set {
    name  = "server.insecure"
    value = "true" # For dev - TLS handled by NGINX Ingress
  }
  set {
    name  = "server.ingress.enabled"
    value = "false" # We'll use our own Ingress via NGINX
  }
  set {
    name  = "configs.cm.application.instanceLabelKey"
    value = "argocd.argoproj.io/instance"
  }
  set {
    name  = "configs.cm.server.insecure"
    value = "true"
  }
  set {
    name  = "configs.cm.server.rootpath"
    value = "/argocd"
  }
  set {
    name  = "configs.rbac.policy.default"
    value = "role:readonly"
  }
  set {
    name  = "configs.rbac.policy.csv"
    value = <<-EOT
	p, role:admin, applications, *, *, *, allow
	p, role:admin, clusters, *, *, *, allow
	p, role:admin, repositories, *, *, *, allow
	p, role:admin, projects, *, *, *, allow
	p, role:admin, gpgkeys, *, *, *, allow
	p, role:readonly, applications, get, *, *, allow
	p, role:readonly, clusters, get, *, *, allow
	p, role:readonly, repositories, get, *, *, allow
	p, role:readonly, projects, get, *, *, allow
	EOT
  }

  # Resource limits for dev
  set {
    name  = "server.resources.limits.cpu"
    value = "500m"
  }
  set {
    name  = "server.resources.limits.memory"
    value = "512Mi"
  }
  set {
    name  = "server.resources.requests.cpu"
    value = "100m"
  }
  set {
    name  = "server.resources.requests.memory"
    value = "256Mi"
  }
  set {
    name  = "repoServer.resources.limits.cpu"
    value = "500m"
  }
  set {
    name  = "repoServer.resources.limits.memory"
    value = "256Mi"
  }
  set {
    name  = "repoServer.resources.requests.cpu"
    value = "100m"
  }
  set {
    name  = "repoServer.resources.requests.memory"
    value = "128Mi"
  }
  set {
    name  = "applicationController.resources.limits.cpu"
    value = "1000m"
  }
  set {
    name  = "applicationController.resources.limits.memory"
    value = "1Gi"
  }
  set {
    name  = "applicationController.resources.requests.cpu"
    value = "200m"
  }
  set {
    name  = "applicationController.resources.requests.memory"
    value = "256Mi"
  }

  # Disable dex (not needed for dev)
  set {
    name  = "dex.enabled"
    value = "false"
  }
  set {
    name  = "notifications.enabled"
    value = "false"
  }
  set {
    name  = "redis.enabled"
    value = "true"
  }
  set {
    name  = "redis-ha.enabled"
    value = "false"
  }

  # Use ECR mirror for images
  set {
    name  = "server.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/argoproj/argocd"
  }
  set {
    name  = "server.image.tag"
    value = "v2.12.5"
  }
  set {
    name  = "repoServer.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/argoproj/argocd"
  }
  set {
    name  = "repoServer.image.tag"
    value = "v2.12.5"
  }
  set {
    name  = "applicationController.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/argoproj/argocd"
  }
  set {
    name  = "applicationController.image.tag"
    value = "v2.12.5"
  }
  set {
    name  = "redis.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/redis"
  }
  set {
    name  = "redis.image.tag"
    value = "7.2.5-alpine"
  }

  depends_on = [kubernetes_namespace.argocd]
}

# ─── Wait for ArgoCD CRDs to be registered ───
# The Helm release installs AppProject and Application CRDs.
# Terraform's Kubernetes provider validates manifests during plan by querying the API server.
# This sleep ensures CRDs are registered before kubernetes_manifest resources are planned/applied.
resource "time_sleep" "wait_for_argocd_crds" {
  depends_on = [helm_release.argocd]

  create_duration = "30s"
}

# ─── ArgoCD Project ───
resource "kubernetes_manifest" "argocd_project" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "AppProject"
    metadata = {
      name      = var.project_name
      namespace = var.namespace
    }
    spec = {
      description = "FinGuard project"
      sourceRepos = [
        var.repo_url
      ]
      destinations = [
        {
          namespace = "*"
          server    = "https://kubernetes.default.svc"
        }
      ]
      clusterResourceWhitelist = [
        {
          group = "*"
          kind  = "*"
        }
      ]
      namespaceResourceWhitelist = [
        {
          group = "*"
          kind  = "*"
        }
      ]
    }
  }
  depends_on = [helm_release.argocd, time_sleep.wait_for_argocd_crds]
}

# ─── ArgoCD Application for FinGuard ───
resource "kubernetes_manifest" "argocd_application_finguard" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "finguard"
      namespace = var.namespace
      labels = {
        "argocd.argoproj.io/instance" = "argocd"
      }
      finalizers = ["resources-finalizer.argocd.argoproj.io"]
    }
    spec = {
      project = var.project_name
      source = {
        repoURL        = var.repo_url
        targetRevision = "main"
        path           = var.repo_path
      }
      destination = {
        server    = "https://kubernetes.default.svc"
        namespace = "finguard"
      }
      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
        syncOptions = [
          "CreateNamespace=true",
          "PrunePropagationPolicy=foreground",
          "PruneLast=true"
        ]
      }
    }
  }
  depends_on = [kubernetes_manifest.argocd_project]
}

# ─── ArgoCD Application for Platform Components (CertManager, ExternalDNS, Monitoring) ───
resource "kubernetes_manifest" "argocd_application_platform" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "platform"
      namespace = var.namespace
      labels = {
        "argocd.argoproj.io/instance" = "argocd"
      }
      finalizers = ["resources-finalizer.argocd.argoproj.io"]
    }
    spec = {
      project = var.project_name
      source = {
        repoURL        = var.repo_url
        targetRevision = "main"
        path           = "deploy/argocd/platform"
      }
      destination = {
        server    = "https://kubernetes.default.svc"
        namespace = "argocd"
      }
      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
        syncOptions = [
          "CreateNamespace=true",
          "PrunePropagationPolicy=foreground",
          "PruneLast=true"
        ]
      }
    }
  }
  depends_on = [kubernetes_manifest.argocd_project]
}