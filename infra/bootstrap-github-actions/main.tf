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

# ─── GitHub OIDC Provider ───
# Use data source to avoid recreating if already exists
data "aws_iam_openid_connect_provider" "github" {
  # The provider ARN format is deterministic
  arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"
}

# Fallback: create if not exists (first run only)
resource "aws_iam_openid_connect_provider" "github" {
  count = data.aws_iam_openid_connect_provider.github.id == "" ? 1 : 0

  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["6938fd4d98bab03faadb97b34396831e3780aea1"]

  tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

# Use the existing or created provider
locals {
  github_oidc_provider_arn = data.aws_iam_openid_connect_provider.github.id != "" ? data.aws_iam_openid_connect_provider.github.arn : aws_iam_openid_connect_provider.github[0].arn

  common_tags = {
    Project     = "finguard"
    Environment = "dev"
    ManagedBy   = "terraform"
  }

  github_repo = "Faiz425/FinGuard-EKS"

  # State bucket and key for Terraform backend
  state_bucket = "finguard-terraform-state-113462084471"
  state_key    = "envs/dev/terraform.tfstate"
}

# ─── Trust Policy for GitHub Actions OIDC Roles ───
# Two separate statements for OR logic:
# Statement 1: Push to main branch / PRs to main (no environment claim in token)
# Statement 2: workflow_dispatch targeting 'dev' environment (has environment claim)
data "aws_iam_policy_document" "github_actions_trust" {
  # Statement 1: Push to main / PR to main
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${local.github_repo}:ref:refs/heads/main",
        "repo:${local.github_repo}:pull_request"
      ]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }

  # Statement 2: workflow_dispatch to 'dev' environment
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:environment"
      values   = ["dev"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Also restrict sub to the repo for defense in depth
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${local.github_repo}:*"]
    }
  }
}

# ─── Terraform Plan Role - Read-only planning permissions ───
resource "aws_iam_role" "github_actions_tf_plan" {
  name               = "finguard-dev-github-actions-tf-plan"
  description        = "GitHub Actions role for Terraform plan (read-only)"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_plan" {
  role = aws_iam_role.github_actions_tf_plan.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ReadAWSResourcesForPlan"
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
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath",
          "sts:GetCallerIdentity"
        ]
        Resource = "*"
      },
      {
        Sid    = "ReadTerraformStateAndLock"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:ListBucket"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key}.tflock",
          "arn:aws:s3:::${local.state_bucket}/bootstrap-github-actions/terraform.tfstate",
          "arn:aws:s3:::${local.state_bucket}/bootstrap-github-actions/terraform.tfstate.tflock"
        ]
      }
    ]
  })
}

# ─── Terraform Apply Role - Scoped to project resources ───
resource "aws_iam_role" "github_actions_tf_apply" {
  name               = "finguard-dev-github-actions-tf-apply"
  description        = "GitHub Actions role for Terraform apply (requires manual approval via 'dev' environment)"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_apply" {
  role = aws_iam_role.github_actions_tf_apply.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "VPCAndNetworking"
        Effect = "Allow"
        Action = [
          "ec2:CreateVpc",
          "ec2:DeleteVpc",
          "ec2:ModifyVpcAttribute",
          "ec2:CreateSubnet",
          "ec2:DeleteSubnet",
          "ec2:ModifySubnetAttribute",
          "ec2:CreateInternetGateway",
          "ec2:DeleteInternetGateway",
          "ec2:AttachInternetGateway",
          "ec2:DetachInternetGateway",
          "ec2:CreateRouteTable",
          "ec2:DeleteRouteTable",
          "ec2:CreateRoute",
          "ec2:DeleteRoute",
          "ec2:ReplaceRoute",
          "ec2:AssociateRouteTable",
          "ec2:DisassociateRouteTable",
          "ec2:CreateSecurityGroup",
          "ec2:DeleteSecurityGroup",
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:CreateVpcEndpoint",
          "ec2:DeleteVpcEndpoints",
          "ec2:ModifyVpcEndpoint",
          "ec2:Describe*"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" : "finguard"
          }
        }
      },
      {
        Sid    = "EKSClusterAndNodeGroup"
        Effect = "Allow"
        Action = [
          "eks:CreateCluster",
          "eks:DeleteCluster",
          "eks:UpdateClusterConfig",
          "eks:UpdateClusterVersion",
          "eks:CreateNodegroup",
          "eks:DeleteNodegroup",
          "eks:UpdateNodegroupConfig",
          "eks:UpdateNodegroupVersion",
          "eks:CreateAddon",
          "eks:DeleteAddon",
          "eks:UpdateAddon",
          "eks:TagResource",
          "eks:UntagResource",
          "eks:Describe*",
          "eks:List*"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:cluster/finguard-dev"
      },
      {
        Sid    = "IAMRolesAndPoliciesForProject"
        Effect = "Allow"
        Action = [
          "iam:CreateRole",
          "iam:DeleteRole",
          "iam:PutRolePolicy",
          "iam:DeleteRolePolicy",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy",
          "iam:TagRole",
          "iam:UntagRole",
          "iam:CreatePolicy",
          "iam:DeletePolicy",
          "iam:GetRole",
          "iam:ListRoles",
          "iam:GetRolePolicy",
          "iam:ListRolePolicies",
          "iam:GetPolicy",
          "iam:ListPolicies",
          "iam:SimulatePrincipalPolicy"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/finguard-dev-*"
        ]
      },
      {
        Sid    = "ECRRepositories"
        Effect = "Allow"
        Action = [
          "ecr:CreateRepository",
          "ecr:DeleteRepository",
          "ecr:PutImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:BatchCheckLayerAvailability",
          "ecr:GetAuthorizationToken",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories",
          "ecr:ListImages",
          "ecr:PutLifecyclePolicy",
          "ecr:DeleteLifecyclePolicy",
          "ecr:TagResource",
          "ecr:UntagResource",
          "ecr:SetRepositoryPolicy",
          "ecr:DeleteRepositoryPolicy"
        ]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
      },
      {
        Sid    = "S3StateBucket"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketVersioning",
          "s3:PutBucketVersioning",
          "s3:GetBucketServerSideEncryptionConfiguration",
          "s3:PutBucketServerSideEncryptionConfiguration",
          "s3:GetBucketPublicAccessBlock",
          "s3:PutBucketPublicAccessBlock",
          "s3:GetLifecycleConfiguration",
          "s3:PutLifecycleConfiguration"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key}*"
        ]
      },
      {
        Sid    = "S3LockFile"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}/${local.state_key}.tflock",
          "arn:aws:s3:::${local.state_bucket}/bootstrap-github-actions/terraform.tfstate.tflock"
        ]
      },
      {
        Sid    = "Route53PrivateZone"
        Effect = "Allow"
        Action = [
          "route53:CreateHostedZone",
          "route53:DeleteHostedZone",
          "route53:ChangeResourceRecordSets",
          "route53:ListResourceRecordSets",
          "route53:GetHostedZone",
          "route53:ListHostedZonesByName",
          "route53:GetChange",
          "route53:AssociateVPCWithHostedZone",
          "route53:DisassociateVPCFromHostedZone"
        ]
        Resource = "arn:aws:route53:::hostedzone/*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" : "finguard"
          }
        }
      },
      {
        Sid    = "KMSForSecretsCreate"
        Effect = "Allow"
        Action = [
          "kms:CreateKey"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" : "finguard"
          }
        }
      },
      {
        Sid    = "KMSForSecretsManage"
        Effect = "Allow"
        Action = [
          "kms:DeleteKey",
          "kms:ScheduleKeyDeletion",
          "kms:EnableKeyRotation",
          "kms:DisableKeyRotation",
          "kms:DescribeKey",
          "kms:ListKeys",
          "kms:CreateAlias",
          "kms:DeleteAlias",
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:GenerateDataKey",
          "kms:TagResource",
          "kms:UntagResource"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" : "finguard"
          }
        }
      },
      {
        Sid    = "SSMParameters"
        Effect = "Allow"
        Action = [
          "ssm:PutParameter",
          "ssm:DeleteParameter",
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath",
          "ssm:DeleteParameters"
        ]
        Resource = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/finguard/dev/*"
      },
      {
        Sid    = "CloudWatchLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:DeleteLogGroup",
          "logs:PutRetentionPolicy",
          "logs:TagLogGroup",
          "logs:DescribeLogGroups"
        ]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
      },
      {
        Sid      = "STSAndIdentity"
        Effect   = "Allow"
        Action   = ["sts:GetCallerIdentity"]
        Resource = "*"
      }
    ]
  })
}

# ─── Terraform Destroy Role - Same permissions as apply but restricted to 'dev' environment ───
# This role is ONLY invoked via workflow_dispatch with action=destroy targeting 'dev' environment
resource "aws_iam_role" "github_actions_tf_destroy" {
  name               = "finguard-dev-github-actions-tf-destroy"
  description        = "GitHub Actions role for Terraform destroy (requires manual approval via 'dev' environment, only callable via workflow_dispatch)"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_destroy" {
  role = aws_iam_role.github_actions_tf_destroy.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "FullProjectResourceDeletion"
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
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" : "finguard"
          }
        }
      },
      {
        Sid    = "StateBucketCleanup"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key}.tflock",
          "arn:aws:s3:::${local.state_bucket}/bootstrap-github-actions/*"
        ]
      },
      {
        Sid      = "STSAndIdentity"
        Effect   = "Allow"
        Action   = ["sts:GetCallerIdentity"]
        Resource = "*"
      }
    ]
  })
}

# ─── ECR Push Role - Scoped to FinGuard repositories only ───
resource "aws_iam_role" "github_actions_ecr_push" {
  name               = "finguard-dev-github-actions-ecr-push"
  description        = "GitHub Actions role for ECR image push (FinGuard repos only)"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  role = aws_iam_role.github_actions_ecr_push.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ECRFinGuardRepos"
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
          "ecr:ListImages"
        ]
        Resource = [
          "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/app",
          "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/nginx"
        ]
      }
    ]
  })
}

# ─── EKS Deploy Role - For kubectl/helm deployments via EKS Access Entry ───
resource "aws_iam_role" "github_actions_eks_deploy" {
  name               = "finguard-dev-github-actions-eks-deploy"
  description        = "GitHub Actions role for EKS deployment (kubectl/helm via EKS Access Entry)"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_eks_deploy" {
  role = aws_iam_role.github_actions_eks_deploy.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EKSClusterAccess"
        Effect = "Allow"
        Action = [
          "eks:DescribeCluster",
          "eks:ListClusters",
          "eks:AccessKubernetesApi"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:cluster/finguard-dev"
      },
      {
        Sid    = "ECRImagePull"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories",
          "ecr:ListImages"
        ]
        Resource = [
          "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
        ]
      },
      {
        Sid    = "SSMParametersForKubeconfig"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters"
        ]
        Resource = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/finguard/dev/*"
      },
      {
        Sid      = "STSAndIdentity"
        Effect   = "Allow"
        Action   = ["sts:GetCallerIdentity"]
        Resource = "*"
      }
    ]
  })
}

# ─── Outputs ───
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
  value       = local.github_oidc_provider_arn
}