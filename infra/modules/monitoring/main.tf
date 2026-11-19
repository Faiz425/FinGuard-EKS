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
resource "kubernetes_namespace" "monitoring" {
  metadata {
    name = var.namespace
    labels = {
      "name" = var.namespace
    }
  }
}

# ─── ServiceAccounts with IRSA Annotations ───
resource "kubernetes_service_account" "prometheus" {
  metadata {
    name      = "prometheus"
    namespace = var.namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = var.prometheus_role_arn
    }
  }
}

resource "kubernetes_service_account" "grafana" {
  metadata {
    name      = "grafana"
    namespace = var.namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = var.grafana_role_arn
    }
  }
}

# Node Exporter ServiceAccount (runs as DaemonSet, needs host access)
resource "kubernetes_service_account" "node_exporter" {
  metadata {
    name      = "node-exporter"
    namespace = var.namespace
  }
}

# Kube State Metrics ServiceAccount
resource "kubernetes_service_account" "kube_state_metrics" {
  metadata {
    name      = "kube-state-metrics"
    namespace = var.namespace
  }
}


# ─── kube-prometheus-stack Helm Release (includes Prometheus, Grafana, AlertManager, node-exporter, kube-state-metrics) ───
resource "helm_release" "kube_prometheus_stack" {
  name       = "kube-prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = "93.3.1"
  namespace  = var.namespace

  # Wait for resources to be ready
  timeout         = 600
  wait_for_jobs   = true
  cleanup_on_fail = true
  # Atomic ensures rollback on failure and avoids "operation in progress" errors
  atomic          = true
  # Adopt existing release in cluster (avoids "cannot re-use a name" error)
  reuse_values    = true
  # Skip CRD installation (CRDs managed separately or already exist)
  skip_crds       = true
  # Don't force recreate on diff
  force_update    = false

  set {
    name  = "prometheus.serviceAccount.name"
    value = "prometheus"
  }
  set {
    name  = "prometheus.serviceAccount.create"
    value = "false"
  }
  set {
    name  = "grafana.serviceAccount.name"
    value = "grafana"
  }
  set {
    name  = "grafana.serviceAccount.create"
    value = "false"
  }
  set {
    name  = "nodeExporter.serviceAccount.name"
    value = "node-exporter"
  }
  set {
    name  = "nodeExporter.serviceAccount.create"
    value = "false"
  }
  set {
    name  = "kubeStateMetrics.serviceAccount.name"
    value = "kube-state-metrics"
  }
  set {
    name  = "kubeStateMetrics.serviceAccount.create"
    value = "false"
  }

  # Prometheus configuration
  set {
    name  = "prometheus.prometheusSpec.retention"
    value = var.retention_days
  }
  set {
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.resources.requests.storage"
    value = var.storage_size
  }
  set {
    name  = "prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues"
    value = "false"
  }
  set {
    name  = "prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues"
    value = "false"
  }

  # Enable EKS control plane metrics via ServiceMonitors
  set {
    name  = "prometheus.prometheusSpec.enableRemoteWriteReceiver"
    value = "false"
  }

  # Disable control-plane components that create ServiceMonitors requiring prometheus.serviceAccount.create=true
  # We use our own IRSA ServiceAccount, so disable these
  set {
    name  = "kubeApiServer.enabled"
    value = "false"
  }
  set {
    name  = "kubeControllerManager.enabled"
    value = "false"
  }
  set {
    name  = "kubeScheduler.enabled"
    value = "false"
  }
  set {
    name  = "kubelet.enabled"
    value = "false"
  }
  set {
    name  = "kubeProxy.enabled"
    value = "false"
  }
  set {
    name  = "kubeEtcd.enabled"
    value = "false"
  }
  set {
    name  = "coreDns.enabled"
    value = "false"
  }

  # Grafana configuration
  set {
    name  = "grafana.enabled"
    value = "true"
  }
  set {
    name  = "grafana.persistence.enabled"
    value = "true"
  }
  set {
    name  = "grafana.persistence.size"
    value = "5Gi"
  }
  set {
    name  = "grafana.adminPassword"
    value = "REDACTED_HISTORICAL_DEFAULT" # Change in production! Use secret in prod.
  }
  set {
    name  = "grafana.sidecar.dashboards.enabled"
    value = "true"
  }
  set {
    name  = "grafana.sidecar.datasources.enabled"
    value = "true"
  }

  # AlertManager (optional, disabled for dev to save resources)
  set {
    name  = "alertmanager.enabled"
    value = "false"
  }

  # Cost optimization for dev
  set {
    name  = "prometheus.prometheusSpec.resources.requests.cpu"
    value = "100m"
  }
  set {
    name  = "prometheus.prometheusSpec.resources.requests.memory"
    value = "500Mi"
  }
  set {
    name  = "prometheus.prometheusSpec.resources.limits.cpu"
    value = "1000m"
  }
  set {
    name  = "prometheus.prometheusSpec.resources.limits.memory"
    value = "2Gi"
  }
  set {
    name  = "grafana.resources.requests.cpu"
    value = "50m"
  }
  set {
    name  = "grafana.resources.requests.memory"
    value = "100Mi"
  }

  depends_on = [
    kubernetes_service_account.prometheus,
    kubernetes_service_account.grafana,
    kubernetes_service_account.node_exporter,
    kubernetes_service_account.kube_state_metrics,
  ]
}

# ─── ServiceMonitor for EKS Control Plane (API server, scheduler, controller-manager) ───
# Disabled: CRDs may not be installed during destroy
# resource "kubernetes_manifest" "eks_control_plane_servicemonitor" {
#   manifest = {
#     apiVersion = "monitoring.coreos.com/v1"
#     kind       = "ServiceMonitor"
#     metadata = {
#       name      = "eks-control-plane"
#       namespace = var.namespace
#       labels = {
#         "release" = "kube-prometheus-stack"
#       }
#     }
#     spec = {
#       selector = {
#         matchLabels = {
#           "k8s-app" = "eks-control-plane"
#         }
#       }
#       endpoints = [
#         {
#           port   = "https"
#           scheme = "https"
#           tlsConfig = {
#             insecureSkipVerify = true
#           }
#           interval = "30s"
#         }
#       ]
#       namespaceSelector = {
#         matchNames = ["kube-system"]
#       }
#     }
#   }
# }

# ─── ServiceMonitor for kubelet (node metrics) ───
# Disabled: CRDs may not be installed during destroy
# resource "kubernetes_manifest" "kubelet_servicemonitor" {
#   manifest = {
#     apiVersion = "monitoring.coreos.com/v1"
#     kind       = "ServiceMonitor"
#     metadata = {
#       name      = "kubelet"
#       namespace = var.namespace
#       labels = {
#         "release" = "kube-prometheus-stack"
#       }
#     }
#     spec = {
#       selector = {
#         matchLabels = {
#           "k8s-app" = "kubelet"
#         }
#       }
#       endpoints = [
#         {
#           port   = "https-metrics"
#           scheme = "https"
#           tlsConfig = {
#             insecureSkipVerify = true
#           }
#           interval = "30s"
#         }
#       ]
#       namespaceSelector = {
#         matchNames = ["kube-system"]
#       }
#     }
#   }
# }