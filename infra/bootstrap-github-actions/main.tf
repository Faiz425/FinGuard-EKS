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

  # State bucket and keys for Terraform backend
  state_bucket = "finguard-terraform-state-113462084471"
  # Stage 1 and Stage 2 use separate state keys
  state_key_stage1    = "envs/dev/stage1-aws/terraform.tfstate"
  state_key_stage2    = "envs/dev/stage2-k8s/terraform.tfstate"
  state_key_bootstrap = "bootstrap-github-actions/terraform.tfstate"

  # GitHub OIDC subject patterns (immutable format with owner/repo IDs)
  # Format: repo:{owner}@{owner_id}/{repo}@{repo_id}:{ref}
  # Owner ID: 218770757, Repo ID: 1454070290
  github_owner_id = "218770757"
  github_repo_id  = "1454070290"

  # Push to main branch
  sub_main_push = "repo:Faiz425@${local.github_owner_id}/FinGuard-EKS@${local.github_repo_id}:ref:refs/heads/main"
  # Pull request to main
  sub_pr_main = "repo:Faiz425@${local.github_owner_id}/FinGuard-EKS@${local.github_repo_id}:pull_request"
  # workflow_dispatch targeting 'dev' environment (exact environment subject)
  sub_env_dev = "repo:Faiz425@${local.github_owner_id}/FinGuard-EKS@${local.github_repo_id}:environment:dev"
}

# =========================================================================
# ROLE-SPECIFIC TRUST POLICIES
# =========================================================================

# ─── tf-plan: Push to main, PR to main, workflow_dispatch (no environment) ───
data "aws_iam_policy_document" "tf_plan_trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub_main_push, local.sub_pr_main]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# ─── tf-apply: ONLY workflow_dispatch with environment=dev ───
data "aws_iam_policy_document" "tf_apply_trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub_env_dev]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# ─── tf-destroy: ONLY workflow_dispatch with environment=dev ───
data "aws_iam_policy_document" "tf_destroy_trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub_env_dev]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# ─── ecr-push: ONLY push to main branch (no PR, no environment) ───
data "aws_iam_policy_document" "ecr_push_trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub_main_push]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# ─── eks-deploy: Push to main branch OR workflow_dispatch with environment=dev ───
data "aws_iam_policy_document" "eks_deploy_trust" {
  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub_main_push, local.sub_env_dev]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# =========================================================================
# TERRAFORM PLAN ROLE - Read-only planning permissions
# =========================================================================
resource "aws_iam_role" "github_actions_tf_plan" {
  name               = "finguard-dev-github-actions-tf-plan"
  description        = "GitHub Actions role for Terraform plan (read-only)"
  assume_role_policy = data.aws_iam_policy_document.tf_plan_trust.json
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
          "ecr:ListImages",
          "ecr:GetLifecyclePolicy",
          "ecr:GetRepositoryPolicy",
          "ecr:ListTagsForResource",
          "eks:DescribeCluster",
          "eks:ListClusters",
          "eks:ListAccessEntries",
          "eks:DescribeAccessEntry",
          "eks:ListAssociatedAccessPolicies",
          "eks:DescribeNodegroup",
          "eks:DescribeAddon",
          "iam:GetRole",
          "iam:ListRoles",
          "iam:GetRolePolicy",
          "iam:ListRolePolicies",
          "iam:GetPolicy",
          "iam:ListPolicies",
          "iam:SimulatePrincipalPolicy",
          "iam:ListAttachedRolePolicies",
          "kms:DescribeKey",
          "kms:ListKeys",
          "kms:GetKeyPolicy",
          "kms:GetKeyRotationStatus",
          "kms:ListResourceTags",
          "kms:ListAliases",
          "route53:ListHostedZones",
          "route53:ListResourceRecordSets",
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath",
          "sts:GetCallerIdentity"
        ]
        Resource = "*"
        # Checkov skip: tf-plan role requires read-only access to many AWS services for Terraform planning; wildcards limited to Describe/List actions only
        # checkov:skip=CKV_AWS_355:Read-only plan role requires Describe/List wildcards across multiple services; no write permissions granted
        # checkov:skip=CKV_AWS_288:Resource wildcard required for read-only planning across all project resources; no write access
      },
      {
        Sid    = "ReadTerraformState"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:ListBucket"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}"
        ]
      },
      {
        Sid    = "ManageTerraformLockFiles"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}.tflock"
        ]
      }
    ]
  })
}

# =========================================================================
# TERRAFORM APPLY ROLE - Scoped to project resources with proper tag conditions
# =========================================================================
resource "aws_iam_role" "github_actions_tf_apply" {
  name               = "finguard-dev-github-actions-tf-apply"
  description        = "GitHub Actions role for Terraform apply (requires manual approval via 'dev' environment)"
  assume_role_policy = data.aws_iam_policy_document.tf_apply_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_apply" {
  role = aws_iam_role.github_actions_tf_apply.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # VPC & Networking - separate create vs manage vs describe
      {
        Sid    = "VPCCreate"
        Effect = "Allow"
        Action = [
          "ec2:CreateVpc",
          "ec2:CreateSubnet",
          "ec2:CreateInternetGateway",
          "ec2:CreateRouteTable",
          "ec2:CreateRoute",
          "ec2:CreateSecurityGroup",
          "ec2:CreateVpcEndpoint",
          "ec2:CreateTags"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      # Fallback for EC2 create actions where RequestTag condition may not be evaluated
      # (some EC2 create APIs don't pass tags in the request; scoped to minimal required actions)
      {
        Sid    = "VPCCreateFallback"
        Effect = "Allow"
        Action = [
          "ec2:CreateSubnet",
          "ec2:CreateRouteTable",
          "ec2:CreateSecurityGroup",
          "ec2:CreateRoute",
          "ec2:CreateVpcEndpoint"
        ]
        Resource = "*"
      },
      {
        Sid    = "VPCManage"
        Effect = "Allow"
        Action = [
          "ec2:DeleteVpc",
          "ec2:DeleteSubnet",
          "ec2:DeleteInternetGateway",
          "ec2:DeleteRouteTable",
          "ec2:DeleteRoute",
          "ec2:DeleteSecurityGroup",
          "ec2:DeleteVpcEndpoints",
          "ec2:ModifyVpcAttribute",
          "ec2:ModifySubnetAttribute",
          "ec2:AttachInternetGateway",
          "ec2:DetachInternetGateway",
          "ec2:ReplaceRoute",
          "ec2:AssociateRouteTable",
          "ec2:DisassociateRouteTable",
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:ModifyVpcEndpoint"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "VPCDescribe"
        Effect = "Allow"
        Action = [
          "ec2:Describe*"
        ]
        Resource = "*"
        # checkov:skip=CKV_AWS_355:Read-only Describe actions required for Terraform planning; no write permissions granted
        # checkov:skip=CKV_AWS_288:Resource wildcard required for read-only planning across all VPC resources; no write access
      },
      {
        Sid    = "ELBCreate"
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:CreateLoadBalancer",
          "elasticloadbalancing:CreateListener",
          "elasticloadbalancing:CreateTargetGroup",
          "elasticloadbalancing:AddTags"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "ELBManage"
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:DeleteLoadBalancer",
          "elasticloadbalancing:DeleteListener",
          "elasticloadbalancing:DeleteTargetGroup",
          "elasticloadbalancing:ModifyLoadBalancerAttributes",
          "elasticloadbalancing:ModifyListener",
          "elasticloadbalancing:ModifyTargetGroup",
          "elasticloadbalancing:RegisterTargets",
          "elasticloadbalancing:DeregisterTargets",
          "elasticloadbalancing:Set*",
          "elasticloadbalancing:AddTags",
          "elasticloadbalancing:RemoveTags"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "ELBDescribe"
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:Describe*"
        ]
        Resource = "*"
      },

      # EKS Cluster & Node Group
      {
        Sid    = "EKSCreate"
        Effect = "Allow"
        Action = [
          "eks:CreateCluster",
          "eks:CreateNodegroup",
          "eks:CreateAddon",
          "eks:TagResource"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "EKSManage"
        Effect = "Allow"
        Action = [
          "eks:DeleteCluster",
          "eks:DeleteNodegroup",
          "eks:DeleteAddon",
          "eks:UpdateClusterConfig",
          "eks:UpdateClusterVersion",
          "eks:UpdateNodegroupConfig",
          "eks:UpdateNodegroupVersion",
          "eks:UpdateAddon",
          "eks:TagResource",
          "eks:UntagResource"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:cluster/finguard-dev"
      },
      # EKS Access Entry Management - cluster-scoped operations
      {
        Sid    = "EKSAccessEntryClusterManage"
        Effect = "Allow"
        Action = [
          "eks:CreateAccessEntry",
          "eks:ListAccessEntries"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:cluster/finguard-dev"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # EKS Access Entry Management - access-entry-scoped operations
      {
        Sid    = "EKSAccessEntryManage"
        Effect = "Allow"
        Action = [
          "eks:DeleteAccessEntry",
          "eks:DescribeAccessEntry",
          "eks:AssociateAccessPolicy",
          "eks:DisassociateAccessPolicy",
          "eks:ListAssociatedAccessPolicies"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:access-entry/finguard-dev/*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # EKS Access Policies - no resource-level permissions supported
      {
        Sid    = "EKSAccessPoliciesList"
        Effect = "Allow"
        Action = [
          "eks:ListAccessPolicies"
        ]
        Resource = "*"
      },
      {
        Sid    = "EKSDescribe"
        Effect = "Allow"
        Action = [
          "eks:Describe*",
          "eks:List*"
        ]
        Resource = "*"
      },

      # IAM Roles & Policies for Project
      {
        Sid    = "IAMCreate"
        Effect = "Allow"
        Action = [
          "iam:CreateRole",
          "iam:CreatePolicy",
          "iam:TagRole",
          "iam:TagPolicy"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/finguard-dev-*"
        ]
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "IAMManage"
        Effect = "Allow"
        Action = [
          "iam:DeleteRole",
          "iam:DeletePolicy",
          "iam:PutRolePolicy",
          "iam:DeleteRolePolicy",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy",
          "iam:TagRole",
          "iam:UntagRole"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/finguard-dev-*"
        ]
      },
      {
        Sid    = "IAMDescribe"
        Effect = "Allow"
        Action = [
          "iam:GetRole",
          "iam:ListRoles",
          "iam:GetRolePolicy",
          "iam:ListRolePolicies",
          "iam:GetPolicy",
          "iam:ListPolicies",
          "iam:SimulatePrincipalPolicy",
          "iam:ListAttachedRolePolicies"
        ]
        Resource = "*"
      },
      # ECR Repositories - separate auth token from repo operations
      {
        Sid    = "ECRGetAuthToken"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Sid    = "ECRRepoCreate"
        Effect = "Allow"
        Action = [
          "ecr:CreateRepository",
          "ecr:TagResource"
        ]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "ECRRepoManage"
        Effect = "Allow"
        Action = [
          "ecr:DeleteRepository",
          "ecr:PutLifecyclePolicy",
          "ecr:DeleteLifecyclePolicy",
          "ecr:TagResource",
          "ecr:UntagResource",
          "ecr:SetRepositoryPolicy",
          "ecr:DeleteRepositoryPolicy"
        ]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "ECRImageOperations"
        Effect = "Allow"
        Action = [
          "ecr:PutImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories",
          "ecr:ListImages",
          "ecr:ListTagsForResource"
        ]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
      },
      # ECR DescribeRepositories for specific app repo (required by Terraform during plan/apply)
      {
        Sid      = "ECRDescribeAppRepo"
        Effect   = "Allow"
        Action   = ["ecr:DescribeRepositories"]
        Resource = "arn:aws:ecr:eu-west-2:113462084471:repository/finguard-dev-app"
      },
      # ECR ListTagsForResource for specific app repo (required by Terraform during plan/apply)
      {
        Sid      = "ECRListTagsAppRepo"
        Effect   = "Allow"
        Action   = ["ecr:ListTagsForResource"]
        Resource = "arn:aws:ecr:eu-west-2:113462084471:repository/finguard-dev-app"
      },
      # ECR GetLifecyclePolicy and GetRepositoryPolicy for specific app repo (required by Terraform during plan/apply)
      {
        Sid      = "ECRGetPolicyAppRepo"
        Effect   = "Allow"
        Action   = ["ecr:GetLifecyclePolicy", "ecr:GetRepositoryPolicy"]
        Resource = "arn:aws:ecr:eu-west-2:113462084471:repository/finguard-dev-app"
      },

      # S3 State Bucket
      {
        Sid    = "S3StateBucketManage"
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
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}*"
        ]
      },
      {
        Sid    = "S3LockFileManage"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}.tflock"
        ]
      },

      # Route53 Private Zone
      {
        Sid    = "Route53Create"
        Effect = "Allow"
        Action = [
          "route53:CreateHostedZone",
          "route53:AssociateVPCWithHostedZone"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "Route53Manage"
        Effect = "Allow"
        Action = [
          "route53:DeleteHostedZone",
          "route53:ChangeResourceRecordSets",
          "route53:DisassociateVPCFromHostedZone",
          "route53:ChangeTagsForResource"
        ]
        Resource = "arn:aws:route53:::hostedzone/*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "Route53Describe"
        Effect = "Allow"
        Action = [
          "route53:ListResourceRecordSets",
          "route53:GetHostedZone",
          "route53:ListHostedZonesByName",
          "route53:GetChange"
        ]
        Resource = "*"
      },

      # KMS - separate create vs manage vs describe
      {
        Sid    = "KMSCreate"
        Effect = "Allow"
        Action = [
          "kms:CreateKey",
          "kms:TagResource",
          "kms:PutKeyPolicy",
          "kms:CreateAlias",
          "kms:CreateGrant"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      # Fallback for KMS create actions where RequestTag condition may not be evaluated
      # (some KMS APIs don't pass tags in the request; scoped to minimal required actions)
      {
        Sid    = "KMSCreateFallback"
        Effect = "Allow"
        Action = [
          "kms:CreateAlias",
          "kms:DeleteAlias",
          "kms:CreateGrant",
          "kms:PutKeyPolicy"
        ]
        Resource = "*"
      },
      {
        Sid    = "KMSManage"
        Effect = "Allow"
        Action = [
          "kms:DeleteKey",
          "kms:ScheduleKeyDeletion",
          "kms:EnableKeyRotation",
          "kms:DisableKeyRotation",
          "kms:CreateAlias",
          "kms:DeleteAlias",
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:GenerateDataKey",
          "kms:TagResource",
          "kms:UntagResource",
          "kms:PutKeyPolicy"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "KMSDescribe"
        Effect = "Allow"
        Action = [
          "kms:DescribeKey",
          "kms:ListKeys",
          "kms:ListAliases",
          "kms:GetKeyRotationStatus",
          "kms:GetKeyPolicy",
          "kms:ListResourceTags"
        ]
        Resource = "*"
      },
      # KMS ListResourceTags for specific EKS secrets key (required by Terraform during plan/apply)
      {
        Sid      = "KMSListResourceTagsEKSKey"
        Effect   = "Allow"
        Action   = ["kms:ListResourceTags"]
        Resource = "arn:aws:kms:eu-west-2:113462084471:key/0d3ba9de-4f69-4828-9941-94a4d467c2ed"
      },

      # SSM Parameters
      {
        Sid    = "SSMManage"
        Effect = "Allow"
        Action = [
          "ssm:PutParameter",
          "ssm:DeleteParameter",
          "ssm:DeleteParameters"
        ]
        Resource = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/finguard/dev/*"
      },
      {
        Sid    = "SSMDescribe"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/finguard/dev/*"
      },

      # CloudWatch Logs
      {
        Sid    = "CloudWatchLogsCreate"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup"
        ]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
        Condition = {
          StringEquals = {
            "aws:RequestTag/Project" = "finguard"
          }
        }
      },
      {
        Sid    = "CloudWatchLogsManage"
        Effect = "Allow"
        Action = [
          "logs:DeleteLogGroup",
          "logs:PutRetentionPolicy",
          "logs:TagLogGroup"
        ]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
      },
      {
        Sid    = "CloudWatchLogsDescribe"
        Effect = "Allow"
        Action = [
          "logs:DescribeLogGroups"
        ]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
      },

      # IAM PassRole - required for EKS node group, EKS addons, etc.
      {
        Sid    = "IAMPassRole"
        Effect = "Allow"
        Action = [
          "iam:PassRole"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*"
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

# ─── TERRAFORM APPLY ROLE - Multiple managed policies (avoids 6KB/10KB limits) ───
# Split permissions across logical policy groups to stay under IAM policy size limits

# Policy 1: Network (VPC, Subnets, IGW, Routes, SG, VPC Endpoints, ELB)
resource "aws_iam_policy" "github_actions_tf_apply_network" {
  name        = "finguard-dev-github-actions-tf-apply-network"
  description = "Network permissions for Terraform apply (VPC, ELB)"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # VPC Create
      {
        Sid    = "VPCCreate"
        Effect = "Allow"
        Action = [
          "ec2:CreateVpc",
          "ec2:CreateSubnet",
          "ec2:CreateInternetGateway",
          "ec2:CreateRouteTable",
          "ec2:CreateRoute",
          "ec2:CreateSecurityGroup",
          "ec2:CreateVpcEndpoint",
          "ec2:CreateTags"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      # VPC Create Fallback
      {
        Sid    = "VPCCreateFallback"
        Effect = "Allow"
        Action = [
          "ec2:CreateSubnet",
          "ec2:CreateRouteTable",
          "ec2:CreateSecurityGroup",
          "ec2:CreateRoute",
          "ec2:CreateVpcEndpoint"
        ]
        Resource = "*"
      },
      # VPC Manage
      {
        Sid    = "VPCManage"
        Effect = "Allow"
        Action = [
          "ec2:DeleteVpc",
          "ec2:DeleteSubnet",
          "ec2:DeleteInternetGateway",
          "ec2:DeleteRouteTable",
          "ec2:DeleteRoute",
          "ec2:DeleteSecurityGroup",
          "ec2:DeleteVpcEndpoints",
          "ec2:ModifyVpcAttribute",
          "ec2:ModifySubnetAttribute",
          "ec2:AttachInternetGateway",
          "ec2:DetachInternetGateway",
          "ec2:ReplaceRoute",
          "ec2:AssociateRouteTable",
          "ec2:DisassociateRouteTable",
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:ModifyVpcEndpoint"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "finguard" }
        }
      },
      # VPC Describe
      {
        Sid      = "VPCDescribe"
        Effect   = "Allow"
        Action   = ["ec2:Describe*"]
        Resource = "*"
      },
      # ELB Create
      {
        Sid    = "ELBCreate"
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:CreateLoadBalancer",
          "elasticloadbalancing:CreateListener",
          "elasticloadbalancing:CreateTargetGroup",
          "elasticloadbalancing:AddTags"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      # ELB Manage
      {
        Sid    = "ELBManage"
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:DeleteLoadBalancer",
          "elasticloadbalancing:DeleteListener",
          "elasticloadbalancing:DeleteTargetGroup",
          "elasticloadbalancing:ModifyLoadBalancerAttributes",
          "elasticloadbalancing:ModifyListener",
          "elasticloadbalancing:ModifyTargetGroup",
          "elasticloadbalancing:RegisterTargets",
          "elasticloadbalancing:DeregisterTargets",
          "elasticloadbalancing:Set*",
          "elasticloadbalancing:AddTags",
          "elasticloadbalancing:RemoveTags"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "finguard" }
        }
      },
      # ELB Describe
      {
        Sid      = "ELBDescribe"
        Effect   = "Allow"
        Action   = ["elasticloadbalancing:Describe*"]
        Resource = "*"
      }
    ]
  })
}

# Policy 2: EKS (Cluster, Node Group, Addons, Access Entries)
resource "aws_iam_policy" "github_actions_tf_apply_eks" {
  name        = "finguard-dev-github-actions-tf-apply-eks"
  description = "EKS permissions for Terraform apply"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # EKS Create
      {
        Sid    = "EKSCreate"
        Effect = "Allow"
        Action = [
          "eks:CreateCluster",
          "eks:CreateNodegroup",
          "eks:CreateAddon",
          "eks:TagResource"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      # EKS Manage
      {
        Sid    = "EKSManage"
        Effect = "Allow"
        Action = [
          "eks:DeleteCluster",
          "eks:DeleteNodegroup",
          "eks:DeleteAddon",
          "eks:UpdateClusterConfig",
          "eks:UpdateClusterVersion",
          "eks:UpdateNodegroupConfig",
          "eks:UpdateNodegroupVersion",
          "eks:UpdateAddon",
          "eks:TagResource",
          "eks:UntagResource"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:cluster/finguard-dev"
      },
      # EKS Access Entry - cluster ops
      {
        Sid    = "EKSAccessEntryClusterManage"
        Effect = "Allow"
        Action = [
          "eks:CreateAccessEntry",
          "eks:ListAccessEntries"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:cluster/finguard-dev"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "finguard" }
        }
      },
      # EKS Access Entry - entry ops
      {
        Sid    = "EKSAccessEntryManage"
        Effect = "Allow"
        Action = [
          "eks:DeleteAccessEntry",
          "eks:DescribeAccessEntry",
          "eks:AssociateAccessPolicy",
          "eks:DisassociateAccessPolicy",
          "eks:ListAssociatedAccessPolicies"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:access-entry/finguard-dev/*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "finguard" }
        }
      },
      # EKS Access Policies List
      {
        Sid      = "EKSAccessPoliciesList"
        Effect   = "Allow"
        Action   = ["eks:ListAccessPolicies"]
        Resource = "*"
      },
      # EKS Describe/List
      {
        Sid      = "EKSDescribe"
        Effect   = "Allow"
        Action   = ["eks:Describe*", "eks:List*"]
        Resource = "*"
      }
    ]
  })
}

# Policy 3: IAM (Roles, Policies, PassRole)
resource "aws_iam_policy" "github_actions_tf_apply_iam" {
  name        = "finguard-dev-github-actions-tf-apply-iam"
  description = "IAM permissions for Terraform apply"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # IAM Create
      {
        Sid    = "IAMCreate"
        Effect = "Allow"
        Action = [
          "iam:CreateRole",
          "iam:CreatePolicy",
          "iam:TagRole",
          "iam:TagPolicy"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/finguard-dev-*"
        ]
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      # IAM Manage
      {
        Sid    = "IAMManage"
        Effect = "Allow"
        Action = [
          "iam:DeleteRole",
          "iam:DeletePolicy",
          "iam:PutRolePolicy",
          "iam:DeleteRolePolicy",
          "iam:AttachRolePolicy",
          "iam:DetachRolePolicy",
          "iam:TagRole",
          "iam:UntagRole"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/finguard-dev-*"
        ]
      },
      # IAM Describe
      {
        Sid    = "IAMDescribe"
        Effect = "Allow"
        Action = [
          "iam:GetRole",
          "iam:ListRoles",
          "iam:GetRolePolicy",
          "iam:ListRolePolicies",
          "iam:GetPolicy",
          "iam:ListPolicies",
          "iam:SimulatePrincipalPolicy",
          "iam:ListAttachedRolePolicies"
        ]
        Resource = "*"
      },
      # IAM PassRole
      {
        Sid      = "IAMPassRole"
        Effect   = "Allow"
        Action   = ["iam:PassRole"]
        Resource = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*"]
      }
    ]
  })
}

# Policy 4: ECR (Repositories, Images)
resource "aws_iam_policy" "github_actions_tf_apply_ecr" {
  name        = "finguard-dev-github-actions-tf-apply-ecr"
  description = "ECR permissions for Terraform apply"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # ECR Get Auth Token
      {
        Sid      = "ECRGetAuthToken"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      # ECR Repo Create
      {
        Sid      = "ECRRepoCreate"
        Effect   = "Allow"
        Action   = ["ecr:CreateRepository", "ecr:TagResource"]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      # ECR Repo Manage
      {
        Sid    = "ECRRepoManage"
        Effect = "Allow"
        Action = [
          "ecr:DeleteRepository",
          "ecr:PutLifecyclePolicy",
          "ecr:DeleteLifecyclePolicy",
          "ecr:TagResource",
          "ecr:UntagResource",
          "ecr:SetRepositoryPolicy",
          "ecr:DeleteRepositoryPolicy"
        ]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "finguard" }
        }
      },
      # ECR Image Ops
      {
        Sid    = "ECRImageOperations"
        Effect = "Allow"
        Action = [
          "ecr:PutImage",
          "ecr:InitiateLayerUpload",
          "ecr:UploadLayerPart",
          "ecr:CompleteLayerUpload",
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:GetDownloadUrlForLayer",
          "ecr:DescribeImages",
          "ecr:DescribeRepositories",
          "ecr:ListImages",
          "ecr:ListTagsForResource"
        ]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
      },
      # Specific app repo perms
      {
        Sid      = "ECRDescribeAppRepo"
        Effect   = "Allow"
        Action   = ["ecr:DescribeRepositories"]
        Resource = "arn:aws:ecr:eu-west-2:113462084471:repository/finguard-dev-app"
      },
      {
        Sid      = "ECRListTagsAppRepo"
        Effect   = "Allow"
        Action   = ["ecr:ListTagsForResource"]
        Resource = "arn:aws:ecr:eu-west-2:113462084471:repository/finguard-dev-app"
      },
      {
        Sid      = "ECRGetPolicyAppRepo"
        Effect   = "Allow"
        Action   = ["ecr:GetLifecyclePolicy", "ecr:GetRepositoryPolicy"]
        Resource = "arn:aws:ecr:eu-west-2:113462084471:repository/finguard-dev-app"
      }
    ]
  })
}

# Policy 5: State Storage (S3, Route53, KMS, SSM, CloudWatch Logs, STS)
resource "aws_iam_policy" "github_actions_tf_apply_state" {
  name        = "finguard-dev-github-actions-tf-apply-state"
  description = "State/storage permissions for Terraform apply"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # S3 State Bucket
      {
        Sid    = "S3StateBucketManage"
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
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}*"
        ]
      },
      # S3 Lock Files
      {
        Sid    = "S3LockFileManage"
        Effect = "Allow"
        Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}.tflock"
        ]
      },
      # Route53
      {
        Sid      = "Route53Create"
        Effect   = "Allow"
        Action   = ["route53:CreateHostedZone", "route53:AssociateVPCWithHostedZone"]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      {
        Sid    = "Route53Manage"
        Effect = "Allow"
        Action = [
          "route53:DeleteHostedZone",
          "route53:ChangeResourceRecordSets",
          "route53:DisassociateVPCFromHostedZone",
          "route53:ChangeTagsForResource"
        ]
        Resource = "arn:aws:route53:::hostedzone/*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "finguard" }
        }
      },
      {
        Sid    = "Route53Describe"
        Effect = "Allow"
        Action = [
          "route53:ListResourceRecordSets",
          "route53:GetHostedZone",
          "route53:ListHostedZonesByName",
          "route53:GetChange"
        ]
        Resource = "*"
      },
      # KMS
      {
        Sid    = "KMSCreate"
        Effect = "Allow"
        Action = [
          "kms:CreateKey",
          "kms:TagResource",
          "kms:PutKeyPolicy",
          "kms:CreateAlias",
          "kms:CreateGrant"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      {
        Sid      = "KMSCreateFallback"
        Effect   = "Allow"
        Action   = ["kms:CreateAlias", "kms:DeleteAlias", "kms:CreateGrant", "kms:PutKeyPolicy"]
        Resource = "*"
      },
      {
        Sid    = "KMSManage"
        Effect = "Allow"
        Action = [
          "kms:DeleteKey",
          "kms:ScheduleKeyDeletion",
          "kms:EnableKeyRotation",
          "kms:DisableKeyRotation",
          "kms:CreateAlias",
          "kms:DeleteAlias",
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:GenerateDataKey",
          "kms:TagResource",
          "kms:UntagResource",
          "kms:PutKeyPolicy"
        ]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Project" = "finguard" }
        }
      },
      {
        Sid    = "KMSDescribe"
        Effect = "Allow"
        Action = [
          "kms:DescribeKey",
          "kms:ListKeys",
          "kms:ListAliases",
          "kms:GetKeyRotationStatus",
          "kms:GetKeyPolicy",
          "kms:ListResourceTags"
        ]
        Resource = "*"
      },
      {
        Sid      = "KMSListResourceTagsEKSKey"
        Effect   = "Allow"
        Action   = ["kms:ListResourceTags"]
        Resource = "arn:aws:kms:eu-west-2:113462084471:key/0d3ba9de-4f69-4828-9941-94a4d467c2ed"
      },
      # SSM
      {
        Sid      = "SSMManage"
        Effect   = "Allow"
        Action   = ["ssm:PutParameter", "ssm:DeleteParameter", "ssm:DeleteParameters"]
        Resource = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/finguard/dev/*"
      },
      {
        Sid      = "SSMDescribe"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath"]
        Resource = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/finguard/dev/*"
      },
      # CloudWatch Logs
      {
        Sid      = "CloudWatchLogsCreate"
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup"]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
        Condition = {
          StringEquals = { "aws:RequestTag/Project" = "finguard" }
        }
      },
      {
        Sid      = "CloudWatchLogsManage"
        Effect   = "Allow"
        Action   = ["logs:DeleteLogGroup", "logs:PutRetentionPolicy", "logs:TagLogGroup"]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
      },
      {
        Sid      = "CloudWatchLogsDescribe"
        Effect   = "Allow"
        Action   = ["logs:DescribeLogGroups"]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
      },
      # STS
      {
        Sid      = "STSAndIdentity"
        Effect   = "Allow"
        Action   = ["sts:GetCallerIdentity"]
        Resource = "*"
      }
    ]
  })
}

# Attach all policies to tf-apply role
resource "aws_iam_role_policy_attachment" "github_actions_tf_apply_network" {
  role       = aws_iam_role.github_actions_tf_apply.name
  policy_arn = aws_iam_policy.github_actions_tf_apply_network.arn
}

resource "aws_iam_role_policy_attachment" "github_actions_tf_apply_eks" {
  role       = aws_iam_role.github_actions_tf_apply.name
  policy_arn = aws_iam_policy.github_actions_tf_apply_eks.arn
}

resource "aws_iam_role_policy_attachment" "github_actions_tf_apply_iam" {
  role       = aws_iam_role.github_actions_tf_apply.name
  policy_arn = aws_iam_policy.github_actions_tf_apply_iam.arn
}

resource "aws_iam_role_policy_attachment" "github_actions_tf_apply_ecr" {
  role       = aws_iam_role.github_actions_tf_apply.name
  policy_arn = aws_iam_policy.github_actions_tf_apply_ecr.arn
}

resource "aws_iam_role_policy_attachment" "github_actions_tf_apply_state" {
  role       = aws_iam_role.github_actions_tf_apply.name
  policy_arn = aws_iam_policy.github_actions_tf_apply_state.arn
}

# ─── TERRAFORM APPLY ROLE - Inline policy for EKS OIDC provider ───
resource "aws_iam_role_policy" "github_actions_tf_apply_eks_oidc" {
  role = aws_iam_role.github_actions_tf_apply.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CreateEKSOIDCProvider"
        Effect = "Allow"
        Action = [
          "iam:CreateOpenIDConnectProvider",
          "iam:TagOpenIDConnectProvider"
        ]
        Resource = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/oidc.eks.eu-west-2.amazonaws.com/id/*"
      }
    ]
  })
}

# =========================================================================
# TERRAFORM DESTROY ROLE - Narrow permissions scoped to project resources only
# =========================================================================
resource "aws_iam_role" "github_actions_tf_destroy" {
  name               = "finguard-dev-github-actions-tf-destroy"
  description        = "GitHub Actions role for Terraform destroy (requires manual approval via 'dev' environment, only callable via workflow_dispatch)"
  assume_role_policy = data.aws_iam_policy_document.tf_destroy_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_tf_destroy" {
  role = aws_iam_role.github_actions_tf_destroy.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      # VPC & Networking - delete only project-tagged resources
      {
        Sid    = "VPCDestroy"
        Effect = "Allow"
        Action = [
          "ec2:DeleteVpc",
          "ec2:DeleteSubnet",
          "ec2:DeleteInternetGateway",
          "ec2:DeleteRouteTable",
          "ec2:DeleteRoute",
          "ec2:DeleteSecurityGroup",
          "ec2:DeleteVpcEndpoints",
          "ec2:DetachInternetGateway",
          "ec2:DisassociateRouteTable",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:ModifyVpcEndpoint"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # ELB - delete only project-tagged resources
      {
        Sid    = "ELBDestroy"
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:DeleteLoadBalancer",
          "elasticloadbalancing:DeleteListener",
          "elasticloadbalancing:DeleteTargetGroup",
          "elasticloadbalancing:DeregisterTargets",
          "elasticloadbalancing:RemoveTags"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # EKS - delete cluster, node group, addons (cluster-scoped)
      {
        Sid    = "EKSDestroyCluster"
        Effect = "Allow"
        Action = [
          "eks:DeleteCluster",
          "eks:DeleteNodegroup",
          "eks:DeleteAddon",
          "eks:UntagResource"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:cluster/finguard-dev"
      },
      # EKS Access Entries - delete project-tagged entries
      {
        Sid    = "EKSAccessEntryDestroy"
        Effect = "Allow"
        Action = [
          "eks:DeleteAccessEntry",
          "eks:DisassociateAccessPolicy"
        ]
        Resource = "arn:aws:eks:eu-west-2:${data.aws_caller_identity.current.account_id}:access-entry/finguard-dev/*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # IAM - delete only project roles/policies
      {
        Sid    = "IAMDestroy"
        Effect = "Allow"
        Action = [
          "iam:DeleteRole",
          "iam:DeletePolicy",
          "iam:DeleteRolePolicy",
          "iam:DetachRolePolicy",
          "iam:UntagRole"
        ]
        Resource = [
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/finguard-dev-*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:policy/finguard-dev-*"
        ]
      },
      # ECR - delete only project repositories
      {
        Sid    = "ECRDestroy"
        Effect = "Allow"
        Action = [
          "ecr:DeleteRepository",
          "ecr:DeleteLifecyclePolicy",
          "ecr:DeleteRepositoryPolicy",
          "ecr:UntagResource"
        ]
        Resource = "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev/*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # Route53 - delete only project-tagged hosted zones
      {
        Sid    = "Route53Destroy"
        Effect = "Allow"
        Action = [
          "route53:DeleteHostedZone",
          "route53:DisassociateVPCFromHostedZone"
        ]
        Resource = "arn:aws:route53:::hostedzone/*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # S3 State Bucket - full access for cleanup (including lock files)
      {
        Sid    = "StateBucketCleanup"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketVersioning",
          "s3:PutBucketVersioning",
          "s3:GetBucketServerSideEncryptionConfiguration",
          "s3:GetBucketPublicAccessBlock",
          "s3:GetLifecycleConfiguration",
          "s3:PutLifecycleConfiguration"
        ]
        Resource = [
          "arn:aws:s3:::${local.state_bucket}",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}*",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage1}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_stage2}.tflock",
          "arn:aws:s3:::${local.state_bucket}/${local.state_key_bootstrap}.tflock",
          "arn:aws:s3:::${local.state_bucket}/bootstrap-github-actions/*"
        ]
      },
      # KMS - schedule deletion of project-tagged keys only
      {
        Sid    = "KMSDestroy"
        Effect = "Allow"
        Action = [
          "kms:ScheduleKeyDeletion",
          "kms:DisableKeyRotation",
          "kms:DeleteAlias",
          "kms:UntagResource"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "aws:ResourceTag/Project" = "finguard"
          }
        }
      },
      # SSM - delete project parameters
      {
        Sid    = "SSMDestroy"
        Effect = "Allow"
        Action = [
          "ssm:DeleteParameter",
          "ssm:DeleteParameters"
        ]
        Resource = "arn:aws:ssm:eu-west-2:${data.aws_caller_identity.current.account_id}:parameter/finguard/dev/*"
      },
      # CloudWatch Logs - delete project log groups
      {
        Sid    = "CloudWatchLogsDestroy"
        Effect = "Allow"
        Action = [
          "logs:DeleteLogGroup"
        ]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/finguard-dev*"
      },
      # Describe/List permissions for Terraform to read state during destroy
      {
        Sid    = "ReadForDestroy"
        Effect = "Allow"
        Action = [
          "ec2:Describe*",
          "elasticloadbalancing:Describe*",
          "eks:Describe*",
          "eks:List*",
          "eks:ListAccessEntries",
          "eks:DescribeAccessEntry",
          "iam:GetRole",
          "iam:ListRoles",
          "iam:GetPolicy",
          "iam:ListPolicies",
          "iam:ListAttachedRolePolicies",
          "ecr:DescribeRepositories",
          "ecr:ListImages",
          "route53:ListHostedZones",
          "route53:GetHostedZone",
          "kms:DescribeKey",
          "kms:ListKeys",
          "kms:GetKeyPolicy",
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath",
          "logs:DescribeLogGroups"
        ]
        Resource = "*"
        # checkov:skip=CKV_AWS_355:Read-only Describe/List actions required for Terraform destroy planning; no write permissions granted
        # checkov:skip=CKV_AWS_288:Resource wildcard required for read-only destroy planning across all project resources; no write access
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

# =========================================================================
# ECR PUSH ROLE - Scoped to FinGuard repositories only
# =========================================================================
resource "aws_iam_role" "github_actions_ecr_push" {
  name               = "finguard-dev-github-actions-ecr-push"
  description        = "GitHub Actions role for ECR image push (FinGuard repos only)"
  assume_role_policy = data.aws_iam_policy_document.ecr_push_trust.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "github_actions_ecr_push" {
  role = aws_iam_role.github_actions_ecr_push.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ECRGetAuthToken"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Sid    = "ECRFinGuardRepos"
        Effect = "Allow"
        Action = [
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
          "arn:aws:ecr:eu-west-2:${data.aws_caller_identity.current.account_id}:repository/finguard-dev-app"
        ]
      }
    ]
  })
}

# =========================================================================
# EKS DEPLOY ROLE - For kubectl/helm deployments via EKS Access Entry
# =========================================================================
resource "aws_iam_role" "github_actions_eks_deploy" {
  name               = "finguard-dev-github-actions-eks-deploy"
  description        = "GitHub Actions role for EKS deployment (kubectl/helm via EKS Access Entry)"
  assume_role_policy = data.aws_iam_policy_document.eks_deploy_trust.json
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
        Sid    = "ECRGetAuthToken"
        Effect = "Allow"
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Resource = "*"
      },
      {
        Sid    = "ECRImagePull"
        Effect = "Allow"
        Action = [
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