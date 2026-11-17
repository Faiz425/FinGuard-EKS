output "ingress_class_name" {
  description = "IngressClass name for ALB"
  value       = "alb"
}

output "namespace" {
  description = "Namespace where LBC is deployed"
  value       = var.namespace
}

output "service_account_name" {
  description = "ServiceAccount name for LBC"
  value       = "aws-load-balancer-controller"
}
