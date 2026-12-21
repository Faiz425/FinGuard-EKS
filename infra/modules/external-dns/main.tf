
# ExternalDNS Module - DNS Automation with Route 53
# Usage: module "external_dns" { source = "../../modules/external-dns" ... }

terraform {
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.10"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# ─── Namespace ───
resource "kubernetes_namespace" "external_dns" {
  metadata {
    name = var.namespace
    labels = {
      name = var.namespace
    }
  }
}

# ─── ServiceAccount with IRSA Annotation ───
resource "kubernetes_service_account" "external_dns" {
  metadata {
    name      = "external-dns"
    namespace = kubernetes_namespace.external_dns.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = var.external_dns_role_arn
    }
  }
}

# ─── ExternalDNS Helm Release ───
# Using official kubernetes-sigs/external-dns chart (more reliable than Bitnami)
resource "helm_release" "external_dns" {
  name       = "external-dns"
  repository = "https://kubernetes-sigs.github.io/external-dns/"
  chart      = "external-dns"
  version    = var.chart_version
  namespace  = var.namespace

  timeout       = 600
  wait_for_jobs = true
  reset_values  = true
  values = [yamlencode({
    provider       = { name = "aws" }
    serviceAccount = { name = "external-dns", create = false }
    domainFilters  = [var.domain_filter]
    sources        = ["gateway-httproute"]
    txtOwnerId     = var.txt_owner_id
    policy         = "sync"
    env            = [{ name = "AWS_REGION", value = "eu-west-2" }]
    extraArgs = [
      "--aws-zone-type=private",
      "--zone-id-filter=${aws_route53_zone.private[0].zone_id}",
      "--gateway-name=finguard",
      "--gateway-namespace=envoy-gateway-system"
    ]
    resources = {
      requests = { cpu = "25m", memory = "64Mi" }
      limits   = { memory = "128Mi" }
    }
  })]

  depends_on = [kubernetes_service_account.external_dns, aws_iam_role_policy.external_dns]
}

# ─── Private Hosted Zone for dev (no public domain cost) ───
resource "aws_route53_zone" "private" {
  count = 1

  name          = var.domain_filter
  force_destroy = true
  vpc {
    vpc_id = var.vpc_id
  }

  tags = merge(local.common_tags, {
    Name = "${var.project_name}-${var.environment}-private-zone"
  })

  # Checkov skips for private hosted zone (dev environment)
  # CKV2_AWS_38: DNSSEC signing only applies to PUBLIC hosted zones; this is a PRIVATE zone (finguard.local)
  # checkov:skip=CKV2_AWS_38:DNSSEC signing not applicable to private hosted zones; only public zones support DNSSEC
  # CKV2_AWS_39: Query logging not justified for dev private zone; adds cost with minimal operational benefit
  # checkov:skip=CKV2_AWS_39:Query logging not enabled for dev private hosted zone; cost optimization
}

resource "aws_iam_role_policy" "external_dns" {
  name = "finguard-private-dns"
  role = basename(var.external_dns_role_arn)
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["route53:ListHostedZones"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["route53:ListResourceRecordSets", "route53:ChangeResourceRecordSets"]
        Resource = aws_route53_zone.private[0].arn
      }
    ]
  })
}
