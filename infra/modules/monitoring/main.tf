
# Monitoring Module - kube-prometheus-stack (Prometheus, Grafana, AlertManager, Node Exporter, Kube State Metrics)
# Usage: module "monitoring" { source = "../../modules/monitoring" ... }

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

  # Dev-friendly resource sizing (t3.medium = 2 vCPU, 4 GiB)
  # Reduce requests significantly to fit on single node with system pods
  is_dev                     = var.environment == "dev"
  prometheus_requests_cpu    = local.is_dev ? "50m" : "100m"
  prometheus_requests_memory = local.is_dev ? "256Mi" : "500Mi"
  prometheus_limits_cpu      = local.is_dev ? "500m" : "1000m"
  prometheus_limits_memory   = local.is_dev ? "1Gi" : "2Gi"
  grafana_requests_cpu       = local.is_dev ? "25m" : "50m"
  grafana_requests_memory    = local.is_dev ? "64Mi" : "100Mi"
  grafana_limits_cpu         = local.is_dev ? "250m" : "500m"
  grafana_limits_memory      = local.is_dev ? "256Mi" : "512Mi"
  nodeexporter_requests_cpu  = local.is_dev ? "25m" : "50m"
  nodeexporter_requests_mem  = local.is_dev ? "25Mi" : "50Mi"
  nodeexporter_limits_cpu    = local.is_dev ? "100m" : "200m"
  nodeexporter_limits_mem    = local.is_dev ? "50Mi" : "100Mi"
  ksmetrics_requests_cpu     = local.is_dev ? "25m" : "50m"
  ksmetrics_requests_mem     = local.is_dev ? "25Mi" : "50Mi"
  ksmetrics_limits_cpu       = local.is_dev ? "100m" : "200m"
  ksmetrics_limits_mem       = local.is_dev ? "50Mi" : "100Mi"

  # For dev: use emptyDir for Prometheus to avoid PVC binding issues on gp2
  # In prod, use PVC with retention
  prometheus_storage_type = local.is_dev ? "emptyDir" : "pvc"
}

# ─── Providers (configured for EKS cluster) ───
provider "kubernetes" {
  host                   = var.cluster_endpoint
  cluster_ca_certificate = base64decode(var.ca_certificate_base64)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", var.aws_region]
  }
}

provider "helm" {
  kubernetes {
    host                   = var.cluster_endpoint
    cluster_ca_certificate = base64decode(var.ca_certificate_base64)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", var.aws_region]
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
    namespace = kubernetes_namespace.monitoring.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = var.prometheus_role_arn
    }
  }
}

resource "kubernetes_service_account" "grafana" {
  metadata {
    name      = "grafana"
    namespace = kubernetes_namespace.monitoring.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = var.grafana_role_arn
    }
  }
}

# Node Exporter ServiceAccount (runs as DaemonSet, needs host access)
resource "kubernetes_service_account" "node_exporter" {
  metadata {
    name      = "node-exporter"
    namespace = kubernetes_namespace.monitoring.metadata[0].name
  }
}

# Kube State Metrics ServiceAccount
resource "kubernetes_service_account" "kube_state_metrics" {
  metadata {
    name      = "kube-state-metrics"
    namespace = kubernetes_namespace.monitoring.metadata[0].name
  }
}

# ─── kube-prometheus-stack Helm Release ───
# Chart version 67.0.0 corresponds to kube-prometheus-stack with Prometheus 2.53.x, Grafana 10.x
# Write values to a local file to avoid Helm --set parsing issues with complex nested objects
locals {
  monitoring_values = templatefile("${path.module}/values/monitoring.yaml.tpl", {
    is_dev                     = local.is_dev
    retention_days             = var.retention_days
    storage_size               = var.storage_size
    storage_class_name         = var.storage_class_name
    grafana_admin_password     = var.grafana_admin_password
    prometheus_requests_cpu    = local.prometheus_requests_cpu
    prometheus_requests_memory = local.prometheus_requests_memory
    prometheus_limits_cpu      = local.prometheus_limits_cpu
    prometheus_limits_memory   = local.prometheus_limits_memory
    grafana_requests_cpu       = local.grafana_requests_cpu
    grafana_requests_memory    = local.grafana_requests_memory
    grafana_limits_cpu         = local.grafana_limits_cpu
    grafana_limits_memory      = local.grafana_limits_memory
    nodeexporter_requests_cpu  = local.nodeexporter_requests_cpu
    nodeexporter_requests_mem  = local.nodeexporter_requests_mem
    nodeexporter_limits_cpu    = local.nodeexporter_limits_cpu
    nodeexporter_limits_mem    = local.nodeexporter_limits_mem
    ksmetrics_requests_cpu     = local.ksmetrics_requests_cpu
    ksmetrics_requests_mem     = local.ksmetrics_requests_mem
    ksmetrics_limits_cpu       = local.ksmetrics_limits_cpu
    ksmetrics_limits_mem       = local.ksmetrics_limits_mem
  })
}

resource "helm_release" "kube_prometheus_stack" {
  name       = "kube-prometheus-stack"
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = var.chart_version
  namespace  = var.namespace

  # Increased timeout: 30 minutes (1800s) with NO atomic rollback
  # kube-prometheus-stack is heavy; disable atomic to preserve resources on failure for debugging
  timeout         = 1800
  wait_for_jobs   = true
  atomic          = false
  cleanup_on_fail = false
  reuse_values    = false
  skip_crds       = false # Install CRDs for ServiceMonitor, PodMonitor, etc.
  force_update    = true

  lifecycle {
    ignore_changes = [force_update]
  }

  # Use values file to avoid Helm --set parsing issues
  values = [local.monitoring_values]

  depends_on = [
    kubernetes_service_account.prometheus,
    kubernetes_service_account.grafana,
    kubernetes_service_account.node_exporter,
    kubernetes_service_account.kube_state_metrics,
  ]
}

# ─── Wait for kube-prometheus-stack CRDs to be registered ───
# The Helm release installs ServiceMonitor, PodMonitor, PrometheusRule, and other CRDs.
# Terraform's Kubernetes provider validates manifests during plan by querying the API server.
# This sleep ensures CRDs are registered before any dependent resources are planned/applied.
resource "time_sleep" "wait_for_monitoring_crds" {
  depends_on = [helm_release.kube_prometheus_stack]

  create_duration = "60s"
}

# ─── Grafana Dashboards (ConfigMaps with grafana_dashboard label) ───
# These are auto-discovered by Grafana sidecar (grafana.sidecar.dashboards.enabled = true)
# Dashboards cover: Cluster Overview, Node Resources, Pod Resources, Namespace Resources, FinGuard App

# Cluster Overview Dashboard
resource "kubernetes_config_map" "grafana_dashboard_cluster_overview" {
  metadata {
    name      = "grafana-dashboard-cluster-overview"
    namespace = var.namespace
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    "cluster-overview.json" = jsonencode({
      dashboard = {
        uid           = "cluster-overview"
        title         = "Kubernetes Cluster Overview"
        tags          = ["kubernetes", "cluster", "overview"]
        timezone      = "browser"
        schemaVersion = 16
        version       = 1
        refresh       = "30s"
        time = {
          from = "now-1h"
          to   = "now"
        }
        panels = [
          {
            id          = 1
            title       = "Cluster CPU Usage"
            type        = "timeseries"
            gridPos     = { x = 0, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(rate(container_cpu_usage_seconds_total{container!=\"\",container!=\"POD\"}[5m])) by (node) / sum(node:node_cpu:avg_rate5m) * 100", legendFormat = "{{node}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "percent", thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "yellow", value = 70 }, { color = "red", value = 90 }] } } }
          },
          {
            id          = 2
            title       = "Cluster Memory Usage"
            type        = "timeseries"
            gridPos     = { x = 12, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(container_memory_working_set_bytes{container!=\"\",container!=\"POD\"}) by (node) / sum(node_memory_MemTotal_bytes) by (node) * 100", legendFormat = "{{node}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "percent", thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "yellow", value = 75 }, { color = "red", value = 90 }] } } }
          },
          {
            id          = 3
            title       = "Pod Count by Namespace"
            type        = "bargauge"
            gridPos     = { x = 0, y = 8, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "count(kube_pod_info) by (namespace)", legendFormat = "{{namespace}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "short" } }
          },
          {
            id          = 4
            title       = "Node Count & Status"
            type        = "stat"
            gridPos     = { x = 12, y = 8, w = 6, h = 4 }
            datasource  = "Prometheus"
            targets     = [{ expr = "count(kube_node_status_condition{condition=\"Ready\",status=\"true\"})", refId = "A" }]
            fieldConfig = { defaults = { unit = "short", color = { mode = "thresholds" }, thresholds = { mode = "absolute", steps = [{ color = "green", value = null }] } } }
          },
          {
            id          = 5
            title       = "Unschedulable Pods"
            type        = "stat"
            gridPos     = { x = 18, y = 8, w = 6, h = 4 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(kube_pod_status_unschedulable)", refId = "A" }]
            fieldConfig = { defaults = { unit = "short", color = { mode = "thresholds" }, thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "red", value = 1 }] } } }
          }
        ]
      },
      overwrite = true
    })
  }
}

# Node Resources Dashboard
resource "kubernetes_config_map" "grafana_dashboard_node_resources" {
  metadata {
    name      = "grafana-dashboard-node-resources"
    namespace = var.namespace
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    "node-resources.json" = jsonencode({
      dashboard = {
        uid           = "node-resources"
        title         = "Node Resources Detail"
        tags          = ["kubernetes", "nodes", "resources"]
        timezone      = "browser"
        schemaVersion = 16
        version       = 1
        refresh       = "30s"
        time          = { from = "now-1h", to = "now" }
        panels = [
          {
            id          = 1
            title       = "CPU Usage per Node"
            type        = "timeseries"
            gridPos     = { x = 0, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(rate(node_cpu_seconds_total{mode!=\"idle\"}[5m])) by (instance)", legendFormat = "{{instance}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "percent", thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "yellow", value = 0.7 }, { color = "red", value = 0.9 }] } } }
          },
          {
            id          = 2
            title       = "Memory Usage per Node"
            type        = "timeseries"
            gridPos     = { x = 12, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "(node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes) / node_memory_MemTotal_bytes", legendFormat = "{{instance}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "percent", thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "yellow", value = 0.75 }, { color = "red", value = 0.9 }] } } }
          },
          {
            id          = 3
            title       = "Disk Usage per Node"
            type        = "timeseries"
            gridPos     = { x = 0, y = 8, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "(node_filesystem_size_bytes{fstype!=\"tmpfs\"} - node_filesystem_free_bytes{fstype!=\"tmpfs\"}) / node_filesystem_size_bytes{fstype!=\"tmpfs\"}", legendFormat = "{{instance}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "percent", thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "yellow", value = 0.8 }, { color = "red", value = 0.95 }] } } }
          },
          {
            id         = 4
            title      = "Network I/O per Node"
            type       = "timeseries"
            gridPos    = { x = 12, y = 8, w = 12, h = 8 }
            datasource = "Prometheus"
            targets = [
              { expr = "rate(node_network_receive_bytes_total[5m])", legendFormat = "{{instance}} RX", refId = "A" },
              { expr = "rate(node_network_transmit_bytes_total[5m])", legendFormat = "{{instance}} TX", refId = "B" }
            ]
            fieldConfig = { defaults = { unit = "Bps" } }
          }
        ]
      },
      overwrite = true
    })
  }
}

# Pod Resources Dashboard
resource "kubernetes_config_map" "grafana_dashboard_pod_resources" {
  metadata {
    name      = "grafana-dashboard-pod-resources"
    namespace = var.namespace
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    "pod-resources.json" = jsonencode({
      dashboard = {
        uid           = "pod-resources"
        title         = "Pod Resources Detail"
        tags          = ["kubernetes", "pods", "resources"]
        timezone      = "browser"
        schemaVersion = 16
        version       = 1
        refresh       = "30s"
        time          = { from = "now-1h", to = "now" }
        panels = [
          {
            id          = 1
            title       = "Top 10 Pods by CPU Usage"
            type        = "table"
            gridPos     = { x = 0, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "topk(10, sum(rate(container_cpu_usage_seconds_total{container!=\"\",container!=\"POD\"}[5m])) by (namespace, pod))", format = "table", refId = "A" }]
            fieldConfig = { defaults = { unit = "cores" } }
          },
          {
            id          = 2
            title       = "Top 10 Pods by Memory Usage"
            type        = "table"
            gridPos     = { x = 12, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "topk(10, sum(container_memory_working_set_bytes{container!=\"\",container!=\"POD\"}) by (namespace, pod))", format = "table", refId = "A" }]
            fieldConfig = { defaults = { unit = "bytes" } }
          },
          {
            id          = 3
            title       = "Pod Restarts (Last Hour)"
            type        = "bargauge"
            gridPos     = { x = 0, y = 8, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "increase(kube_pod_container_status_restarts_total[1h])", legendFormat = "{{namespace}}/{{pod}}/{{container}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "short", thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "yellow", value = 5 }, { color = "red", value = 10 }] } } }
          },
          {
            id         = 4
            title      = "Pod Phase Distribution"
            type       = "piechart"
            gridPos    = { x = 12, y = 8, w = 12, h = 8 }
            datasource = "Prometheus"
            targets    = [{ expr = "count(kube_pod_status_phase) by (phase)", legendFormat = "{{phase}}", refId = "A" }]
          }
        ]
      },
      overwrite = true
    })
  }
}

# Namespace Resources Dashboard
resource "kubernetes_config_map" "grafana_dashboard_namespace_resources" {
  metadata {
    name      = "grafana-dashboard-namespace-resources"
    namespace = var.namespace
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    "namespace-resources.json" = jsonencode({
      dashboard = {
        uid           = "namespace-resources"
        title         = "Namespace Resources"
        tags          = ["kubernetes", "namespaces", "resources"]
        timezone      = "browser"
        schemaVersion = 16
        version       = 1
        refresh       = "30s"
        time          = { from = "now-1h", to = "now" }
        panels = [
          {
            id          = 1
            title       = "CPU Usage by Namespace"
            type        = "timeseries"
            gridPos     = { x = 0, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(rate(container_cpu_usage_seconds_total{container!=\"\",container!=\"POD\"}[5m])) by (namespace)", legendFormat = "{{namespace}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "cores" } }
          },
          {
            id          = 2
            title       = "Memory Usage by Namespace"
            type        = "timeseries"
            gridPos     = { x = 12, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(container_memory_working_set_bytes{container!=\"\",container!=\"POD\"}) by (namespace)", legendFormat = "{{namespace}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "bytes" } }
          },
          {
            id          = 3
            title       = "Pod Count by Namespace"
            type        = "bargauge"
            gridPos     = { x = 0, y = 8, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "count(kube_pod_info) by (namespace)", legendFormat = "{{namespace}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "short" } }
          },
          {
            id         = 4
            title      = "Network I/O by Namespace"
            type       = "timeseries"
            gridPos    = { x = 12, y = 8, w = 12, h = 8 }
            datasource = "Prometheus"
            targets = [
              { expr = "sum(rate(pod_network_receive_bytes_total[5m])) by (namespace)", legendFormat = "{{namespace}} RX", refId = "A" },
              { expr = "sum(rate(pod_network_transmit_bytes_total[5m])) by (namespace)", legendFormat = "{{namespace}} TX", refId = "B" }
            ]
            fieldConfig = { defaults = { unit = "Bps" } }
          }
        ]
      },
      overwrite = true
    })
  }
}

# FinGuard App Dashboard
resource "kubernetes_config_map" "grafana_dashboard_finguard_app" {
  metadata {
    name      = "grafana-dashboard-finguard-app"
    namespace = var.namespace
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    "finguard-app.json" = jsonencode({
      dashboard = {
        uid           = "finguard-app"
        title         = "FinGuard Application"
        tags          = ["finguard", "application", "business"]
        timezone      = "browser"
        schemaVersion = 16
        version       = 1
        refresh       = "30s"
        time          = { from = "now-1h", to = "now" }
        panels = [
          {
            id          = 1
            title       = "HTTP Request Rate"
            type        = "timeseries"
            gridPos     = { x = 0, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(rate(http_requests_total[5m])) by (handler, code)", legendFormat = "{{handler}} {{code}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "reqps" } }
          },
          {
            id          = 2
            title       = "HTTP Request Latency (p95)"
            type        = "timeseries"
            gridPos     = { x = 12, y = 0, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le, handler))", legendFormat = "{{handler}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "s", thresholds = { mode = "absolute", steps = [{ color = "green", value = null }, { color = "yellow", value = 0.5 }, { color = "red", value = 1 }] } } }
          },
          {
            id          = 3
            title       = "Active Pods"
            type        = "stat"
            gridPos     = { x = 0, y = 8, w = 6, h = 4 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(kube_pod_info{namespace=\"finguard\",app_kubernetes_io_name=\"finguard\"})", refId = "A" }]
            fieldConfig = { defaults = { unit = "short", color = { mode = "thresholds" }, thresholds = { mode = "absolute", steps = [{ color = "red", value = null }, { color = "green", value = 2 }] } } }
          },
          {
            id          = 4
            title       = "CPU Usage"
            type        = "timeseries"
            gridPos     = { x = 6, y = 8, w = 12, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(rate(container_cpu_usage_seconds_total{namespace=\"finguard\",pod=~\".*finguard.*\",container!=\"POD\"}[5m])) by (pod)", legendFormat = "{{pod}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "cores" } }
          },
          {
            id          = 5
            title       = "Memory Usage"
            type        = "timeseries"
            gridPos     = { x = 18, y = 8, w = 6, h = 8 }
            datasource  = "Prometheus"
            targets     = [{ expr = "sum(container_memory_working_set_bytes{namespace=\"finguard\",pod=~\".*finguard.*\",container!=\"POD\"}) by (pod)", legendFormat = "{{pod}}", refId = "A" }]
            fieldConfig = { defaults = { unit = "bytes" } }
          }
        ]
      },
      overwrite = true
    })
  }
}

removed {
  from = local_file.monitoring_values

  lifecycle {
    destroy = false
  }
}
