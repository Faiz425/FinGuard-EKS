output "prometheus_url" {
  description = "Prometheus service URL (internal)"
  value       = "http://kube-prometheus-stack-prometheus.${var.namespace}.svc.cluster.local:9090"
}

output "grafana_url" {
  description = "Grafana service URL (internal)"
  value       = "http://kube-prometheus-stack-grafana.${var.namespace}.svc.cluster.local:80"
}

output "namespace" {
  description = "Monitoring namespace"
  value       = var.namespace
}
