output "nginx_ingress_role_arn" {
  description = "IRSA role ARN for NGINX Ingress Controller"
  value       = aws_iam_role.irsa["nginx_ingress"].arn
}

output "prometheus_role_arn" {
  description = "IRSA role ARN for Prometheus"
  value       = aws_iam_role.irsa["prometheus"].arn
}

output "grafana_role_arn" {
  description = "IRSA role ARN for Grafana"
  value       = aws_iam_role.irsa["grafana"].arn
}

output "falco_role_arn" {
  description = "IRSA role ARN for Falco runtime security"
  value       = aws_iam_role.irsa["falco"].arn
}

output "kyverno_role_arn" {
  description = "IRSA role ARN for Kyverno policy engine"
  value       = aws_iam_role.irsa["kyverno"].arn
}

output "cert_manager_role_arn" {
  description = "IRSA role ARN for Cert Manager"
  value       = aws_iam_role.irsa["cert_manager"].arn
}

output "external_dns_role_arn" {
  description = "IRSA role ARN for ExternalDNS"
  value       = aws_iam_role.irsa["external_dns"].arn
}

output "trivy_scanner_role_arn" {
  description = "IRSA role ARN for Trivy scanner (CI)"
  value       = aws_iam_role.irsa["trivy_scanner"].arn
}

output "ebs_csi_driver_role_arn" {
  description = "IRSA role ARN for EBS CSI Driver"
  value       = aws_iam_role.irsa["ebs_csi_driver"].arn
}

# Map of all roles for easy iteration
output "all_irsa_roles" {
  description = "Map of all IRSA role names to ARNs"
  value       = { for k, v in aws_iam_role.irsa : k => v.arn }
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