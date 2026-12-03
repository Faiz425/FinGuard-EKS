locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # OIDC provider ARN from managed resource
  oidc_provider_arn = aws_iam_openid_connect_provider.eks.arn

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

# ─── EKS OIDC Provider (managed by this module) ───
# Creates/manages the IAM OIDC provider for the EKS cluster's issuer URL.
# This ensures the provider exists before IRSA roles reference it.
# The old provider (558017B9E2330CE91EF0A15E559CBA6C) is left untouched.
resource "aws_iam_openid_connect_provider" "eks" {
  url             = var.cluster_oidc_issuer_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["9e99a48a9960b14926bb7f3b02e22da2b0ab7280"] # Amazon EKS OIDC thumbprint (AWS managed)
  tags            = local.common_tags
}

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

    condition {
      test     = "StringEquals"
      variable = "${replace(var.cluster_oidc_issuer_url, "https://", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# ─── IAM Roles (one per service account) ───
resource "aws_iam_role" "irsa" {
  for_each = local.service_accounts

  # Preserve the existing EBS CSI role name to avoid an unnecessary IAM replacement.
  name               = "${var.project_name}-${var.environment}-${each.key == "ebs_csi_driver" ? "ebs-csi-driver" : each.key}"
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
        # Checkov skip: NGINX Ingress controller requires broad EC2/ELB/ACM permissions to manage load balancers
        # checkov:skip=CKV_AWS_355:NGINX Ingress controller needs wildcard Describe/Create/Modify/Delete for ELB resources
        # checkov:skip=CKV_AWS_288:Resource wildcard required for ELB/ACM/Shield/WAF resources managed by controller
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
        # checkov:skip=CKV_AWS_290:NGINX Ingress controller requires write access to manage ELB resources; ResourceTag condition not supported for all ELB APIs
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
        # Checkov skip: Prometheus requires read access to CloudWatch/EC2/EKS/Tagging for service discovery and metrics
        # checkov:skip=CKV_AWS_355:Prometheus needs wildcard read access for CloudWatch/EC2/EKS/Tagging service discovery
        # checkov:skip=CKV_AWS_288:Resource wildcard required for cross-service read-only discovery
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
        # checkov:skip=CKV_AWS_355:Grafana needs wildcard read access for CloudWatch metrics and logs
        # checkov:skip=CKV_AWS_288:Resource wildcard required for cross-service read-only metrics/logs access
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
        # checkov:skip=CKV_AWS_355:Falco needs wildcard to publish custom metrics to CloudWatch
        # checkov:skip=CKV_AWS_290:CloudWatch PutMetricData requires wildcard resource; no resource-level permissions supported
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
        # checkov:skip=CKV_AWS_355:Falco Security Hub integration requires wildcard for BatchImportFindings
        # checkov:skip=CKV_AWS_290:Security Hub BatchImportFindings requires wildcard resource; no resource-level permissions supported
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
        # checkov:skip=CKV_AWS_355:Cert Manager ACME DNS01 requires wildcard Route53 access for certificate validation
        # checkov:skip=CKV_AWS_290:Route53 ChangeResourceRecordSets requires wildcard resource; hosted zone ARN not known at policy creation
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
        # checkov:skip=CKV_AWS_355:External DNS needs wildcard Route53 access to manage DNS records
        # checkov:skip=CKV_AWS_290:Route53 ChangeResourceRecordSets requires wildcard resource; hosted zone ARN not known at policy creation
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
        # checkov:skip=CKV_AWS_355:Trivy scanner needs wildcard ECR access to scan repositories
        # checkov:skip=CKV_AWS_288:Resource wildcard required for ECR read operations across all repositories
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
        # checkov:skip=CKV_AWS_355:KMS Decrypt/GenerateDataKey for ECR requires wildcard with ViaService condition
        # checkov:skip=CKV_AWS_288:Resource wildcard with ViaService condition limits scope to ECR service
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
        # checkov:skip=CKV_AWS_355:EBS CSI Driver needs wildcard EC2 access for volume lifecycle management
        # checkov:skip=CKV_AWS_290:EC2 volume operations require wildcard resource; resource-level permissions not available for all actions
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