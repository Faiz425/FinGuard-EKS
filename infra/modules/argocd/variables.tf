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
  description = "Kubernetes namespace for ArgoCD"
  type        = string
  default     = "argocd"
}

variable "chart_version" {
  description = "ArgoCD Helm chart version"
  type        = string
  default     = "7.7.12"
}

variable "repo_url" {
  description = "Git repository URL for ArgoCD applications"
  type        = string
}

variable "repo_path" {
  description = "Path in repository for ArgoCD application manifests"
  type        = string
  default     = "deploy/argocd/applications"
}