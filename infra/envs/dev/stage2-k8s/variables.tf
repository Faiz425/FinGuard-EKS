variable "cluster_name" {
  description = "EKS cluster name from Stage 1."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID from Stage 1."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the internal NLB."
  type        = list(string)
}

variable "external_dns_role_arn" {
  description = "ExternalDNS IRSA role ARN from Stage 1."
  type        = string
}

variable "load_balancer_controller_role_arn" {
  description = "AWS Load Balancer Controller IRSA role ARN from Stage 1."
  type        = string
}

variable "gitops_repo_url" {
  description = "FinGuard Git repository. For a private repository, register a read-only repo credential in Argo CD."
  type        = string
  default     = "https://github.com/Faiz425/FinGuard-EKS.git"
}

variable "gitops_revision" {
  description = "FinGuard GitOps revision tracked by Argo CD."
  type        = string
  default     = "main"
}
