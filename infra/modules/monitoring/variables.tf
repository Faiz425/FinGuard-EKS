variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "dev"
}

variable "namespace" {
  description = "Kubernetes namespace for monitoring"
  type        = string
  default     = "monitoring"
}

variable "chart_version" {
  description = "kube-prometheus-stack Helm chart version"
  type        = string
}

variable "retention_days" {
  description = "Prometheus data retention"
  type        = string
  default     = "15d"
}

variable "storage_size" {
  description = "PVC size for Prometheus (dev: small, prod: larger)"
  type        = string
  default     = "10Gi"
}

variable "storage_class_name" {
  description = "Storage class name for PVCs (e.g., gp2, gp3)"
  type        = string
  default     = "gp3"
}

variable "grafana_admin_secret" {
  description = "Existing Secret in monitoring, with admin-user and admin-password keys."
  type        = string
}
