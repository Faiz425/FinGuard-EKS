terraform {
  required_providers {
    kubernetes = { source = "hashicorp/kubernetes" }
    helm       = { source = "hashicorp/helm" }
  }
}

resource "kubernetes_namespace" "argocd" {
  metadata {
    name = var.namespace
  }
}

resource "helm_release" "argocd" {
  name          = "argocd"
  repository    = "https://argoproj.github.io/argo-helm"
  chart         = "argo-cd"
  version       = var.chart_version
  namespace     = kubernetes_namespace.argocd.metadata[0].name
  timeout       = 600
  wait_for_jobs = true
  reset_values  = true
  values        = [file("${path.module}/values/argocd.yaml.tpl")]
}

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
          namespace = "finguard"
          server    = "https://kubernetes.default.svc"
        }
      ]
      clusterResourceWhitelist = [
        {
          group = ""
          kind  = "Namespace"
        },
        {
          group = "storage.k8s.io"
          kind  = "StorageClass"
        }
      ]
      namespaceResourceWhitelist = [
        for resource in [
          ["", "Service"], ["", "ServiceAccount"], ["", "PersistentVolumeClaim"],
          ["apps", "Deployment"], ["networking.k8s.io", "NetworkPolicy"],
          ["monitoring.coreos.com", "ServiceMonitor"], ["gateway.networking.k8s.io", "HTTPRoute"],
          ["rbac.authorization.k8s.io", "Role"], ["rbac.authorization.k8s.io", "RoleBinding"]
        ] : { group = resource[0], kind = resource[1] }
      ]
    }
  }
  depends_on = [helm_release.argocd]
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
        "app.kubernetes.io/part-of" = "finguard"
      }
      finalizers = ["resources-finalizer.argocd.argoproj.io"]
    }
    spec = {
      project = var.project_name
      source = {
        repoURL        = var.repo_url
        targetRevision = var.git_revision
        path           = var.repo_path
      }
      destination = {
        server    = "https://kubernetes.default.svc"
        namespace = "finguard"
      }
      syncPolicy = {
        # A merge updates the comparison only. An operator must authorise a sync.
        automated = {
          enabled = false
        }
        retry = { limit = 5 }
        syncOptions = [
          "CreateNamespace=true",
          "PrunePropagationPolicy=foreground",
          "PruneLast=true",
          "SkipDryRunOnMissingResource=true"
        ]
      }
    }
  }
  depends_on = [kubernetes_manifest.argocd_project]
}
