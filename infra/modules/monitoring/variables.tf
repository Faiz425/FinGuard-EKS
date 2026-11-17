variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
}

variable "cluster_endpoint" {
  description = "EKS cluster endpoint"
  type        = string
}

variable "cluster_ca_certificate" {
  description = "Base64-encoded CA certificate"
  type        = string
}

variable "prometheus_role_arn" {
  description = "IRSA role ARN for Prometheus (from IAM module)"
  type        = string
}

variable "grafana_role_arn" {
  description = "IRSA role ARN for Grafana (from IAM module)"
  type        = string
}

variable "project_name" {
  description = "Project name for resource naming"
  type        = string
  default     = "finguard"
}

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

variable "prometheus_version" {
  description = "Prometheus Helm chart version"
  type        = string
  default     = "25.25.0" # kube-prometheus-stack version
}

variable "grafana_version" {
  description = "Grafana Helm chart version (included in kube-prometheus-stack)"
  type        = string
  default     = "6.57.0"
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
