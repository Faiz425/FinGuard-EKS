variable "external_dns_role_arn" {
  description = "IRSA role ARN for ExternalDNS"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for private hosted zone association"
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
  description = "Kubernetes namespace for ExternalDNS"
  type        = string
  default     = "external-dns"
}

variable "chart_version" {
  description = "ExternalDNS Helm chart version (kubernetes-sigs chart v1.x)"
  type        = string
}

variable "domain_filter" {
  description = "Domain filter for ExternalDNS (e.g., finguard.local)"
  type        = string
  default     = "finguard.local"
}

variable "txt_owner_id" {
  description = "TXT owner ID for ExternalDNS record ownership"
  type        = string
  default     = "finguard-dev"
}
