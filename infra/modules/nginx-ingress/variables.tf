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

variable "nginx_ingress_role_arn" {
  description = "IRSA role ARN for AWS Load Balancer Controller (from IAM module)"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID (for ALB subnet discovery)"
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
  description = "Kubernetes namespace for LBC"
  type        = string
  default     = "kube-system"
}

variable "chart_version" {
  description = "AWS Load Balancer Controller Helm chart version"
  type        = string
  default     = "1.8.0"
}

variable "replica_count" {
  description = "Number of LBC replicas (dev: 1, prod: 2+)"
  type        = number
  default     = 1
}
