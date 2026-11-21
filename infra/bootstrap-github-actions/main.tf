terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket       = "finguard-terraform-state-113462084471"
    key          = "bootstrap-github-actions/terraform.tfstate"
    region       = "eu-west-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-west-2"
}

data "aws_caller_identity" "current" {}

# GitHub OIDC Provider (must exist before roles can be created)
# This is a one-time setup - run manually if not present
resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]

  tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

locals {
  common_tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  # GitHub repository for OIDC trust
  github_repo = "Faiz425/FinGuard-EKS"
}

# Trust policy for GitHub Actions OIDC roles
data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${local.github_repo}:*"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# Terraform Plan Role - Read-only planning permissions
resource "aws_iam_role" "github_actions_tf_plan" {
  name               = "finguard-dev-github-actions-tf-plan"
  description        = "GitHub Actions role for Terraform plan"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_plan" {
  role = aws_iam_role.github_actions_tf_plan.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ec2:Describe*",
          "elasticloadbalancing:Describe*",
          "ecr:Describe*",
          "ecr:GetAuthorizationToken",
          "ecr:ListImages",
          "eks:DescribeCluster",
          "eks:ListClusters",
          "iam:GetRole",
          "iam:ListRoles",
          "iam:GetRolePolicy",
          "iam:ListRolePolicies",
          "iam:GetPolicy",
          "iam:ListPolicies",
          "iam:SimulatePrincipalPolicy",
          "kms:DescribeKey",
          "kms:ListKeys",
          "route53:ListHostedZones",
          "route53:ListResourceRecordSets",
          "s3:GetObject",
          "s3:ListBucket",
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath",
          "sts:GetCallerIdentity"
        ]
        Resource = "*"
      }
    ]
  })
}

# Terraform Apply Role - Full infrastructure management
resource "aws_iam_role" "github_actions_tf_apply" {
  name               = "finguard-dev-github-actions-tf-apply"
  description        = "GitHub Actions role for Terraform apply"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_apply" {
  role = aws_iam_role.github_actions_tf_apply.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ec2:*",
          "elasticloadbalancing:*",
          "autoscaling:*",
          "ecr:*",
          "eks:*",
          "iam:*",
          "kms:*",
          "route53:*",
          "s3:*",
          "ssm:*",
          "cloudformation:*",
          "logs:*",
          "events:*",
          "sns:*",
          "sqs:*",
          "kinesis:*",
          "dynamodb:*",
          "rds:*",
          "elasticache:*",
          "secretsmanager:*",
          "acm:*",
          "shield:*",
          "wafv2:*",
          "globalaccelerator:*",
          "sts:GetCallerIdentity"
        ]
        Resource = "*"
      }
    ]
  })
}

# Terraform Destroy Role - Same as apply but separate for least privilege
resource "aws_iam_role" "github_actions_tf_destroy" {
  name               = "finguard-dev-github-actions-tf-destroy"
  description        = "GitHub Actions role for Terraform destroy"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_destroy" {
  role = aws_iam_role.github_actions_tf_destroy.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ec2:*",
          "elasticloadbalancing:*",
          "autoscaling:*",
          "ecr:*",
          "eks:*",
          "iam:*",
          "kms:*",
          "route53:*",
          "s3:*",
          "ssm:*",
          "cloudformation:*",
          "logs:*",
          "events:*",
          "sns:*",
          "sqs:*",
          "kinesis:*",
          "dynamodb:*",
          "rds:*",
          "elasticache:*",
          "secretsmanager:*",
          "acm:*",
          "shield:*",
          "wafv2:*",
          "globalaccelerator:*",
          "sts:GetCallerIdentity"
        ]
        Resource = "*"
      }
    ]
  })
}

# ECR Push Role - For Docker image pushes
resource "aws_iam_role" "github_actions_ecr_push" {
  name               = "finguard-dev-github-actions-ecr-push"
  description        = "GitHub Actions role for ECR image push"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  role = aws_iam_role.github_actions_ecr_push.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories",
          "ecr:ListImages",
          "ecr:ListTagsForResource",
          "ecr:TagResource",
          "ecr:UntagResource"
        ]
        Resource = [
          "arn:aws:ecr:eu-west-2:113462084471:repository/finguard-dev/*"
        ]
      }
    ]
  })
}

# EKS Deploy Role - For kubectl/helm deployments
resource "aws_iam_role" "github_actions_eks_deploy" {
  name               = "finguard-dev-github-actions-eks-deploy"
  description        = "GitHub Actions role for EKS deployment"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_eks_deploy" {
  role = aws_iam_role.github_actions_eks_deploy.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "eks:DescribeCluster",
          "eks:ListClusters",
          "eks:AccessKubernetesApi",
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ecr:GetAuthorizationToken",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories",
          "ecr:ListImages",
          "sts:GetCallerIdentity"
        ]
        Resource = "*"
      }
    ]
  })
}

# Outputs
output "github_actions_tf_plan_role_arn" {
  description = "GitHub Actions role ARN for Terraform plan"
  value       = aws_iam_role.github_actions_tf_plan.arn
}

output "github_actions_tf_apply_role_arn" {
  description = "GitHub Actions role ARN for Terraform apply"
  value       = aws_iam_role.github_actions_tf_apply.arn
}

output "github_actions_tf_destroy_role_arn" {
  description = "GitHub Actions role ARN for Terraform destroy"
  value       = aws_iam_role.github_actions_tf_destroy.arn
}

output "github_actions_ecr_push_role_arn" {
  description = "GitHub Actions role ARN for ECR push"
  value       = aws_iam_role.github_actions_ecr_push.arn
}

output "github_actions_eks_deploy_role_arn" {
  description = "GitHub Actions role ARN for EKS deploy"
  value       = aws_iam_role.github_actions_eks_deploy.arn
}

output "github_oidc_provider_arn" {
  description = "GitHub OIDC provider ARN"
  value       = aws_iam_openid_connect_provider.github.arn
}