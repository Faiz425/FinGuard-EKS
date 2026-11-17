locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # OIDC provider ARN from issuer URL
  oidc_provider_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/${replace(var.cluster_oidc_issuer_url, "https://", "")}"

  # Service account namespaces and names
  service_accounts = {
    nginx_ingress = { namespace = "ingress-nginx", name = "ingress-nginx" }
    prometheus    = { namespace = "monitoring", name = "prometheus" }
    grafana       = { namespace = "monitoring", name = "grafana" }
    falco         = { namespace = "falco", name = "falco" }
    kyverno       = { namespace = "kyverno", name = "kyverno" }
    cert_manager  = { namespace = "cert-manager", name = "cert-manager" }
    external_dns  = { namespace = "external-dns", name = "external-dns" }
    trivy_scanner = { namespace = "trivy-system", name = "trivy-scanner" }
  }
}

data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "irsa_trust" {
  for_each = local.service_accounts

  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "${replace(var.cluster_oidc_issuer_url, "https://", "")}:sub"
      values   = ["system:serviceaccount:${each.value.namespace}:${each.value.name}"]
    }
  }
}

# ─── IAM Roles (one per service account) ───
resource "aws_iam_role" "irsa" {
  for_each = local.service_accounts

  name               = "${var.project_name}-${var.environment}-${each.key}"
  description        = "IRSA role for ${each.key} (${each.value.namespace}:${each.value.name})"
  assume_role_policy = data.aws_iam_policy_document.irsa_trust[each.key].json
  tags               = local.common_tags
}

# ─── Role Policies (inline least-privilege policies) ───

# NGINX Ingress - ALB controller permissions
resource "aws_iam_role_policy" "nginx_ingress" {
  role = aws_iam_role.irsa["nginx_ingress"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:Describe*"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:Describe*",
          "elasticloadbalancing:CreateLoadBalancer",
          "elasticloadbalancing:CreateListener",
          "elasticloadbalancing:CreateTargetGroup",
          "elasticloadbalancing:ModifyLoadBalancerAttributes",
          "elasticloadbalancing:ModifyListener",
          "elasticloadbalancing:ModifyTargetGroup",
          "elasticloadbalancing:DeleteLoadBalancer",
          "elasticloadbalancing:DeleteListener",
          "elasticloadbalancing:DeleteTargetGroup",
          "elasticloadbalancing:RegisterTargets",
          "elasticloadbalancing:DeregisterTargets",
          "elasticloadbalancing:Set*",
          "elasticloadbalancing:AddTags",
          "elasticloadbalancing:RemoveTags"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "acm:DescribeCertificate",
          "acm:ListCertificates",
          "acm:GetCertificate"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "shield:CreateProtection",
          "shield:DeleteProtection",
          "shield:DescribeProtection"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "wafv2:GetWebACL",
          "wafv2:AssociateWebACL",
          "wafv2:DisassociateWebACL"
        ]
        Resource = "*"
      }
    ]
  })
}

# Prometheus - CloudWatch metrics, service discovery
resource "aws_iam_role_policy" "prometheus" {
  role = aws_iam_role.irsa["prometheus"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:GetMetricStatistics",
          "cloudwatch:ListMetrics",
          "cloudwatch:GetMetricData"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeRegions",
          "ec2:DescribeAvailabilityZones",
          "ec2:DescribeSubnets",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DescribeTags"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "eks:DescribeCluster",
          "eks:ListClusters"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "tag:GetResources"
        ]
        Resource = "*"
      }
    ]
  })
}

# Grafana - CloudWatch read
resource "aws_iam_role_policy" "grafana" {
  role = aws_iam_role.irsa["grafana"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:GetMetricStatistics",
          "cloudwatch:ListMetrics",
          "cloudwatch:GetMetricData",
          "logs:DescribeLogGroups",
          "logs:GetLogEvents",
          "logs:FilterLogEvents"
        ]
        Resource = "*"
      }
    ]
  })
}

# Falco - Runtime security (needs broader permissions for kernel events)
resource "aws_iam_role_policy" "falco" {
  role = aws_iam_role.irsa["falco"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogGroups",
          "logs:DescribeLogStreams"
        ]
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/${var.cluster_name}/falco*"
      },
      {
        Effect = "Allow"
        Action = [
          "securityhub:BatchImportFindings"
        ]
        Resource = "*"
      }
    ]
  })
}

# Kyverno - Policy enforcement
resource "aws_iam_role_policy" "kyverno" {
  role = aws_iam_role.irsa["kyverno"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/${var.cluster_name}/kyverno*"
      }
    ]
  })
}

# Cert Manager - ACME DNS01 (Route53)
resource "aws_iam_role_policy" "cert_manager" {
  role = aws_iam_role.irsa["cert_manager"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "route53:GetChange",
          "route53:ListHostedZonesByName",
          "route53:ListResourceRecordSets",
          "route53:ChangeResourceRecordSets"
        ]
        Resource = "*"
      }
    ]
  })
}

# External DNS - Route53 management
resource "aws_iam_role_policy" "external_dns" {
  role = aws_iam_role.irsa["external_dns"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "route53:ChangeResourceRecordSets",
          "route53:ListHostedZones",
          "route53:ListResourceRecordSets"
        ]
        Resource = "*"
      }
    ]
  })
}

# Trivy Scanner - ECR scan, KMS decrypt for CI
resource "aws_iam_role_policy" "trivy_scanner" {
  role = aws_iam_role.irsa["trivy_scanner"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories",
          "ecr:ListImages"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService" = "ecr.${var.aws_region}.amazonaws.com"
          }
        }
      }
    ]
  })
}

# ─── GitHub Actions OIDC Role (for Terraform automation) ───
resource "aws_iam_role" "github_actions" {
  name               = "${var.project_name}-${var.environment}-github-actions"
  description        = "Role for GitHub Actions to run Terraform"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.github_repo}:*"]
    }
  }
}

resource "aws_iam_role_policy" "github_actions" {
  role = aws_iam_role.github_actions.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = [
          "s3:ListBucket",
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::finguard-terraform-state-113462084471",
          "arn:aws:s3:::finguard-terraform-state-113462084471/*"
        ]
      },
      {
        Effect   = "Allow"
        Action   = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:DeleteItem"
        ]
        Resource = "arn:aws:dynamodb:eu-west-2:113462084471:table/terraform-locks"
      },
      {
        Effect   = "Allow"
        Action   = [
          "ec2:*",
          "eks:*",
          "iam:*",
          "ecr:*",
          "elasticloadbalancing:*",
          "route53:*",
          "acm:*",
          "cloudwatch:*",
          "logs:*",
          "kms:*",
          "sts:*"
        ]
        Resource = "*"
      }
    ]
  })
}
