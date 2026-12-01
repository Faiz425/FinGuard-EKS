variable "ca_certificate_base64" {
  description = "Base64 encoded CA certificate from EKS cluster"
  type        = "string"
}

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
    local = {
      source  = "hashicorp/local"
      version = "~> 2.4"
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
  cluster_ca_certificate = var.ca_certificate_base64

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name]
  }
}

provider "helm" {
  kubernetes {
    host                   = var.cluster_endpoint
    cluster_ca_certificate = var.ca_certificate_base64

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
# Write values to a local file to avoid Helm --set parsing issues with commas in CSV
resource "local_file" "argocd_values" {
  content  = templatefile("${path.module}/values/argocd.yaml.tpl", {})
  filename = "${path.module}/.argocd-values.yaml"
}

resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.chart_version
  namespace  = var.namespace

  # Increased timeout: 20 minutes (1200s) with NO atomic rollback
  # Disable atomic to preserve resources on failure for debugging
  timeout         = 1200
  wait_for_jobs   = true
  atomic          = false
  cleanup_on_fail = false
  reuse_values    = true
  reset_values    = false

  # Use values file to avoid Helm --set parsing issues with commas in CSV
  values = [local_file.argocd_values.content]

  depends_on = [kubernetes_namespace.argocd, local_file.argocd_values]
}

# ─── Wait for ArgoCD CRDs to be registered ───
# The Helm release installs AppProject and Application CRDs.
# Terraform's Kubernetes provider validates manifests during plan by querying the API server.
# This sleep ensures CRDs are registered before kubernetes_manifest resources are planned/applied.
resource "time_sleep" "wait_for_argocd_crds" {
  depends_on = [helm_release.argocd]

  create_duration = "60s"
}

# ─── ArgoCD ConfigMap (argocd-cm) ───
resource "kubernetes_manifest" "argocd_cm" {
  count = 0
  manifest = {
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = "argocd-cm"
      namespace = var.namespace
    }
    data = {
      "application.instanceLabelKey" = "argocd.argoproj.io/instance"
      "server.insecure"              = "true"
      "server.rootpath"              = "/argocd"
    }
  }
  depends_on = [helm_release.argocd, time_sleep.wait_for_argocd_crds]

  lifecycle {
    ignore_changes = [metadata]
  }
}

# ─── ArgoCD RBAC ConfigMap (argocd-rbac-cm) ───
resource "kubernetes_manifest" "argocd_rbac_cm" {
  count = 0
  manifest = {
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = "argocd-rbac-cm"
      namespace = var.namespace
    }
    data = {
      "policy.default" = "role:readonly"
      "policy.csv"     = "p,role:admin,applications,*,*,*,allow\np,role:admin,clusters,*,*,*,allow\np,role:admin,repositories,*,*,*,allow\np,role:admin,projects,*,*,*,allow\np,role:admin,gpgkeys,*,*,*,allow\np,role:readonly,applications,get,*,*,allow\np,role:readonly,clusters,get,*,*,allow\np,role:readonly,repositories,get,*,*,allow\np,role:readonly,projects,get,*,*,allow"
    }
  }
  depends_on = [helm_release.argocd, time_sleep.wait_for_argocd_crds]

  lifecycle {
    ignore_changes = [metadata]
  }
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