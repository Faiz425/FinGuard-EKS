variable "vpc_cidr" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for private subnets (one per AZ)"
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24"]
}

variable "availability_zones" {
  description = "Availability zones to use"
  type        = list(string)
  default     = ["eu-west-2a", "eu-west-2b"]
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

variable "enable_nat_gateway" {
  description = "Enable NAT Gateway (costs ~£32/mo) — default false for cost savings"
  type        = bool
  default     = false
}

variable "vpc_endpoints" {
  description = "VPC endpoints to create for private subnet egress"
  type        = list(string)
  default     = ["s3", "ecr.api", "ecr.dkr", "logs", "ec2"]
}

variable "eks_cluster_public_access_cidrs" {
  description = "CIDR blocks allowed to access the EKS cluster public API endpoint (TCP 443). Must match the EKS cluster's public_access_cidrs setting for consistent network/API-layer restrictions. REQUIRED - no default to prevent unrestricted access."
  type        = list(string)
}