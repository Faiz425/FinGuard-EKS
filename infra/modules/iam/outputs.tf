output "external_dns_role_arn" {
  description = "IRSA role ARN for ExternalDNS"
  value       = try(aws_iam_role.irsa["external_dns"].arn, null)
}

output "ebs_csi_driver_role_arn" {
  description = "IRSA role ARN for EBS CSI Driver"
  value       = try(aws_iam_role.irsa["ebs_csi_driver"].arn, null)
}

# Map of all roles for easy iteration
output "all_irsa_roles" {
  description = "Map of all IRSA role names to ARNs"
  value       = { for k, v in aws_iam_role.irsa : k => try(v.arn, null) }
}

# OIDC provider info for reference
output "oidc_provider_arn" {
  description = "EKS OIDC provider ARN (for manual trust policies)"
  value       = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/${replace(var.cluster_oidc_issuer_url, "https://", "")}"
}

# GitHub Actions OIDC Roles (read from bootstrap-managed roles)
output "github_actions_tf_plan_role_arn" {
  description = "GitHub Actions role ARN for Terraform plan"
  value       = data.aws_iam_role.github_actions_tf_plan.arn
}

output "github_actions_tf_apply_role_arn" {
  description = "GitHub Actions role ARN for Terraform apply"
  value       = data.aws_iam_role.github_actions_tf_apply.arn
}

output "github_actions_tf_destroy_role_arn" {
  description = "GitHub Actions role ARN for Terraform destroy"
  value       = data.aws_iam_role.github_actions_tf_destroy.arn
}

output "github_actions_ecr_push_role_arn" {
  description = "GitHub Actions role ARN for ECR push"
  value       = data.aws_iam_role.github_actions_ecr_push.arn
}

output "github_actions_eks_deploy_role_arn" {
  description = "GitHub Actions role ARN for EKS deploy"
  value       = data.aws_iam_role.github_actions_eks_deploy.arn
}
output "vpc_cni_role_arn" {
  description = "VPC CNI IRSA role ARN"
  value       = aws_iam_role.irsa["vpc_cni"].arn
}

output "load_balancer_controller_role_arn" {
  description = "AWS Load Balancer Controller IRSA role ARN"
  value       = aws_iam_role.irsa["load_balancer_controller"].arn
}
