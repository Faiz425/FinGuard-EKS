# Monitoring Module - kube-prometheus-stack (Prometheus, Grafana, AlertManager, Node Exporter, Kube State Metrics)
# Usage: module "monitoring" { source = "../../modules/monitoring" ... }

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

# ─── kube-prometheus-stack Helm Release ───
# Chart version 67.0.0 corresponds to kube-prometheus-stack with Prometheus 2.53.x, Grafana 10.x
resource "helm_release" "kube_prometheus_stack" {
  name       = "kube-prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = var.chart_version
  namespace  = var.namespace

  # Wait for resources to be ready
  timeout         = 600
  wait_for_jobs   = true
  cleanup_on_fail = true
  atomic          = true
  reuse_values    = true
  skip_crds       = false  # Install CRDs for ServiceMonitor, PodMonitor, etc.
  force_update    = false

  # ServiceAccount configuration - use pre-created IRSA accounts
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
    name  = "prometheus.prometheusSpec.storageSpec.volumeClaimTemplate.spec.storageClassName"
    value = "gp3"  # Use gp3 for better price/performance
  }
  set {
    name  = "prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues"
    value = "false"
  }
  set {
    name  = "prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues"
    value = "false"
  }
  set {
    name  = "prometheus.prometheusSpec.enableRemoteWriteReceiver"
    value = "false"
  }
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
  # Use ECR mirror for Prometheus image
  set {
    name  = "prometheus.prometheusSpec.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/prometheus/prometheus"
  }
  set {
    name  = "prometheus.prometheusSpec.image.tag"
    value = "v2.53.2"
  }

  # Disable control-plane components that create ServiceMonitors requiring prometheus.serviceAccount.create=true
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
    name  = "grafana.persistence.storageClassName"
    value = "gp3"
  }
  set {
    name  = "grafana.adminPassword"
    value = var.grafana_admin_password
  }
  set {
    name  = "grafana.sidecar.dashboards.enabled"
    value = "true"
  }
  set {
    name  = "grafana.sidecar.datasources.enabled"
    value = "true"
  }
  set {
    name  = "grafana.resources.requests.cpu"
    value = "50m"
  }
  set {
    name  = "grafana.resources.requests.memory"
    value = "100Mi"
  }
  set {
    name  = "grafana.resources.limits.cpu"
    value = "500m"
  }
  set {
    name  = "grafana.resources.limits.memory"
    value = "512Mi"
  }
  # Use ECR mirror for Grafana image
  set {
    name  = "grafana.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/grafana/grafana"
  }
  set {
    name  = "grafana.image.tag"
    value = "10.4.1"
  }

  # Disable admission webhooks to avoid GHCR image-pull dependency
  set {
    name  = "prometheusOperator.admissionWebhooks.enabled"
    value = "false"
  }
  set {
    name  = "prometheusOperator.admissionWebhooks.patch.enabled"
    value = "false"
  }
  # Use ECR mirror for Prometheus Operator image
  set {
    name  = "prometheusOperator.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/prometheus-operator/prometheus-operator"
  }
  set {
    name  = "prometheusOperator.image.tag"
    value = "v0.74.0"
  }

  # AlertManager (optional, disabled for dev to save resources)
  set {
    name  = "alertmanager.enabled"
    value = "false"
  }

  # Node Exporter configuration
  set {
    name  = "nodeExporter.enabled"
    value = "true"
  }
  set {
    name  = "nodeExporter.resources.requests.cpu"
    value = "50m"
  }
  set {
    name  = "nodeExporter.resources.requests.memory"
    value = "50Mi"
  }
  set {
    name  = "nodeExporter.resources.limits.cpu"
    value = "200m"
  }
  set {
    name  = "nodeExporter.resources.limits.memory"
    value = "100Mi"
  }
  # Use ECR mirror for Node Exporter image
  set {
    name  = "nodeExporter.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/prometheus/node-exporter"
  }
  set {
    name  = "nodeExporter.image.tag"
    value = "v1.8.1"
  }

  # Kube State Metrics configuration
  set {
    name  = "kubeStateMetrics.enabled"
    value = "true"
  }
  set {
    name  = "kubeStateMetrics.resources.requests.cpu"
    value = "50m"
  }
  set {
    name  = "kubeStateMetrics.resources.requests.memory"
    value = "50Mi"
  }
  set {
    name  = "kubeStateMetrics.resources.limits.cpu"
    value = "200m"
  }
  set {
    name  = "kubeStateMetrics.resources.limits.memory"
    value = "100Mi"
  }
  # Use ECR mirror for Kube State Metrics image
  set {
    name  = "kubeStateMetrics.image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/kube-state-metrics/kube-state-metrics"
  }
  set {
    name  = "kubeStateMetrics.image.tag"
    value = "v2.10.1"
  }

  # Prometheus Adapter (for HPA custom metrics)
  set {
    name  = "prometheusAdapter.enabled"
    value = "false"
  }

  depends_on = [
    kubernetes_service_account.prometheus,
    kubernetes_service_account.grafana,
    kubernetes_service_account.node_exporter,
    kubernetes_service_account.kube_state_metrics,
  ]
}