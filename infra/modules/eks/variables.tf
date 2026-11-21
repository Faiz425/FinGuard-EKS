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

variable "ebs_csi_driver_role_arn" {
  description = "IRSA role ARN for EBS CSI Driver addon"
  type        = string
}
