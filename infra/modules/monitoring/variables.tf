variable "ca_certificate_base64" {
  description = "Base64-encoded EKS cluster CA certificate (DER format, from Stage 1)"
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
}

variable "cluster_endpoint" {
  description = "EKS cluster endpoint"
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

variable "chart_version" {
  description = "kube-prometheus-stack Helm chart version"
  type        = string
  default     = "67.0.0"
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

variable "grafana_admin_password" {
  description = "Grafana admin password (sensitive)"
  type        = string
  sensitive   = true
}

variable "storage_class_name" {
  description = "Storage class name for PVCs (e.g., gp2, gp3)"
  type        = string
  default     = "gp3"
}

variable "aws_region" {
  description = "AWS region used by EKS token authentication"
  type        = string
  default     = "eu-west-2"
}
