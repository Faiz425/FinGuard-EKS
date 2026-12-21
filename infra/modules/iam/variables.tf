variable "cluster_oidc_issuer_url" {
  description = "EKS cluster OIDC issuer URL (e.g. https://oidc.eks.eu-west-2.amazonaws.com/id/XXXX)"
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
