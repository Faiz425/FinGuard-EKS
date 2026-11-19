output "namespace" {
  value       = var.namespace
  description = "Namespace where NGINX Ingress Controller is deployed"
}

output "ingress_class_name" {
  value       = "nginx"
  description = "IngressClass name for NGINX Ingress"
}

output "service_name" {
  value       = "ingress-nginx-controller"
  description = "Service name for NGINX Ingress Controller"
}

output "http_node_port" {
  value       = 30080
  description = "NodePort for HTTP traffic"
}

output "https_node_port" {
  value       = 30443
  description = "NodePort for HTTPS traffic"
}