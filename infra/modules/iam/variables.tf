variable "cluster_name" {
  description = "EKS cluster name (for IRSA trust policy)"
  type        = string
}

variable "cluster_oidc_issuer_url" {
  description = "EKS cluster OIDC issuer URL (e.g. https://oidc.eks.eu-west-2.amazonaws.com/id/XXXX)"
  type        = string
}

variable "cluster_oidc_issuer_arn" {
  description = "EKS cluster OIDC issuer ARN (optional, auto-constructed from URL if not provided)"
  type        = string
  default     = ""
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

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "eu-west-2"
}

variable "vpc_id" {
  description = "VPC ID (for S3 gateway endpoint access if needed)"
  type        = string
  default     = ""
}

# Optional: override specific role ARNs if pre-created
variable "additional_role_arns" {
  description = "Map of additional role names to ARNs (for cross-account, etc.)"
  type        = map(string)
  default     = {}
}

variable "github_repo" {
  description = "GitHub repository in format 'owner/repo' (e.g., 'faiz425/EKS-Project')"
  type        = string
  default     = ""
}

