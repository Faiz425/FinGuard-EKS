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
  default     = "1.15.0"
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

variable "create_private_zone" {
  description = "Create private Route53 hosted zone for dev"
  type        = bool
  default     = true
}

variable "aws_region" {
  description = "AWS region used by EKS token authentication"
  type        = string
  default     = "eu-west-2"
}
