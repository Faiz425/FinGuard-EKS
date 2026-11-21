output "namespace" {
  description = "ExternalDNS namespace"
  value       = kubernetes_namespace.external_dns.metadata[0].name
}

output "private_zone_id" {
  description = "Private Route53 hosted zone ID"
  value       = aws_route53_zone.private[0].zone_id
}