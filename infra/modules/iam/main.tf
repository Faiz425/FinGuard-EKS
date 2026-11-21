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
    nginx_ingress  = { namespace = "ingress-nginx", name = "ingress-nginx" }
    prometheus     = { namespace = "monitoring", name = "prometheus" }
    grafana        = { namespace = "monitoring", name = "grafana" }
    falco          = { namespace = "falco", name = "falco" }
    kyverno        = { namespace = "kyverno", name = "kyverno" }
    cert_manager   = { namespace = "cert-manager", name = "cert-manager" }
    external_dns   = { namespace = "external-dns", name = "external-dns" }
    trivy_scanner  = { namespace = "trivy-system", name = "trivy-scanner" }
    ebs_csi_driver = { namespace = "kube-system", name = "ebs-csi-controller-sa" }
  }

  # GitHub Actions role names (managed by bootstrap, not this module)
  github_actions_role_names = {
    tf_plan    = "${var.project_name}-${var.environment}-github-actions-tf-plan"
    tf_apply   = "${var.project_name}-${var.environment}-github-actions-tf-apply"
    tf_destroy = "${var.project_name}-${var.environment}-github-actions-tf-destroy"
    ecr_push   = "${var.project_name}-${var.environment}-github-actions-ecr-push"
    eks_deploy = "${var.project_name}-${var.environment}-github-actions-eks-deploy"
  }
}

data "aws_caller_identity" "current" {}

# ─── GitHub Actions Roles (read-only, managed by bootstrap) ───
data "aws_iam_role" "github_actions_tf_plan" {
  name = local.github_actions_role_names.tf_plan
}

data "aws_iam_role" "github_actions_tf_apply" {
  name = local.github_actions_role_names.tf_apply
}

data "aws_iam_role" "github_actions_tf_destroy" {
  name = local.github_actions_role_names.tf_destroy
}

data "aws_iam_role" "github_actions_ecr_push" {
  name = local.github_actions_role_names.ecr_push
}

data "aws_iam_role" "github_actions_eks_deploy" {
  name = local.github_actions_role_names.eks_deploy
}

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

# EBS CSI Driver - Persistent volume management
resource "aws_iam_role_policy" "ebs_csi_driver" {
  role = aws_iam_role.irsa["ebs_csi_driver"].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ec2:AttachVolume",
          "ec2:CreateSnapshot",
          "ec2:CreateTags",
          "ec2:CreateVolume",
          "ec2:DeleteSnapshot",
          "ec2:DeleteTags",
          "ec2:DeleteVolume",
          "ec2:DescribeInstances",
          "ec2:DescribeSnapshots",
          "ec2:DescribeTags",
          "ec2:DescribeVolumes",
          "ec2:DetachVolume"
        ]
        Resource = "*"
      }
    ]
  })
}

# =========================================================================
# GITHUB ACTIONS OIDC ROLES
# These roles are managed by infra/bootstrap-github-actions (sole owner).
# This module only outputs their ARNs for consumption by other modules.
# =========================================================================

# The bootstrap module creates these roles with role-specific trust policies:
# - tf-plan: repo:Faiz425/FinGuard-EKS:ref:refs/heads/main, repo:Faiz425/FinGuard-EKS:pull_request
# - tf-apply: repo:Faiz425/FinGuard-EKS:environment:dev
# - tf-destroy: repo:Faiz425/FinGuard-EKS:environment:dev
# - ecr-push: repo:Faiz425/FinGuard-EKS:ref:refs/heads/main
# - eks-deploy: repo:Faiz425/FinGuard-EKS:ref:refs/heads/main
#
# The roles are imported into the bootstrap Terraform state.
# This module uses data sources to read the existing role ARNs.