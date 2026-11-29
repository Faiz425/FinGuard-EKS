variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version for the cluster"
  type        = string
  default     = "1.30"
}

variable "vpc_id" {
  description = "VPC ID from VPC module"
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for EKS nodes"
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "Public subnet IDs (for ALB, etc.)"
  type        = list(string)
}

variable "security_group_eks_cluster_id" {
  description = "EKS cluster security group ID"
  type        = string
}

variable "security_group_eks_nodes_id" {
  description = "EKS worker nodes security group ID"
  type        = string
}

variable "node_group_name" {
  description = "Name of the managed node group"
  type        = string
  default     = "primary"
}

variable "node_instance_types" {
  description = "EC2 instance types for node group"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_capacity_type" {
  description = "Capacity type: ON_DEMAND or SPOT"
  type        = string
  default     = "ON_DEMAND"
}

variable "node_min_size" {
  description = "Minimum nodes in ASG"
  type        = number
  default     = 1
}

variable "node_max_size" {
  description = "Maximum nodes in ASG"
  type        = number
  default     = 3
}

variable "node_desired_size" {
  description = "Desired nodes in ASG"
  type        = number
  default     = 1
}

variable "project_name" {
  description = "Project name for tags"
  type        = string
  default     = "finguard"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

variable "cluster_public_access_cidrs" {
  description = "CIDR blocks allowed to access the EKS cluster public API endpoint. Provide your current public IP as a /32 (e.g., ['203.0.113.42/32']). REQUIRED - no default to prevent unrestricted access."
  type        = list(string)
}

variable "node_subnet_ids" {
  description = "Subnet IDs for EKS node group (defaults to private_subnet_ids)"
  type        = list(string)
  default     = null
}
