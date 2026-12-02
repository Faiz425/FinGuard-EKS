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

variable "cert_manager_role_arn" {
  description = "IRSA role ARN for CertManager"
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
  description = "Kubernetes namespace for CertManager"
  type        = string
  default     = "cert-manager"
}

variable "chart_version" {
  description = "CertManager Helm chart version"
  type        = string
  default     = "v1.16.1"
}

variable "aws_region" {
  description = "AWS region used by EKS token authentication"
  type        = string
  default     = "eu-west-2"
}
