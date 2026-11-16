output "cluster_id" {
  value       = aws_eks_cluster.main.id
  description = "EKS cluster ID/name"
}

output "cluster_arn" {
  value       = aws_eks_cluster.main.arn
  description = "EKS cluster ARN"
}

output "cluster_endpoint" {
  value       = aws_eks_cluster.main.endpoint
  description = "EKS cluster API endpoint"
}

output "cluster_certificate_authority_data" {
  value       = aws_eks_cluster.main.certificate_authority[0].data
  description = "Base64-encoded CA cert for kubectl"
  sensitive   = true
}

output "cluster_version" {
  value       = aws_eks_cluster.main.version
  description = "Kubernetes version"
}

output "node_group_id" {
  value       = aws_eks_node_group.primary.id
  description = "Managed node group ID"
}

output "node_group_arn" {
  value       = aws_eks_node_group.primary.arn
  description = "Managed node group ARN"
}

output "node_group_role_arn" {
  value       = aws_iam_role.eks_nodes.arn
  description = "Node group IAM role ARN"
}

output "cluster_role_arn" {
  value       = aws_iam_role.eks_cluster.arn
  description = "Cluster IAM role ARN"
}

output "cluster_oidc_issuer_url" {
  description = "EKS cluster OIDC issuer URL"
  value       = aws_eks_cluster.main.identity[0].oidc[0].issuer
}


