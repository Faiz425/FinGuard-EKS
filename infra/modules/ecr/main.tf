locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # Default lifecycle policy: keep last 10 tagged, delete untagged after 1 day
  default_lifecycle_policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep last 10 tagged images"
        selection = {
          tagStatus      = "tagged"
          countType      = "imageCountMoreThan"
          countNumber    = 10
          tagPatternList = [".*"]
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Delete untagged images after 1 day"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 1
        }
        action = { type = "expire" }
      }
    ]
  })

  # Lifecycle policy for MUTABLE repos (app) - keep 10 tagged, expire untagged after 1 day
  mutable_lifecycle_policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep last 10 tagged images"
        selection = {
          tagStatus      = "tagged"
          countType      = "imageCountMoreThan"
          countNumber    = 10
          tagPatternList = [".*"]
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Delete untagged images after 1 day"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 1
        }
        action = { type = "expire" }
      }
    ]
  })

  # Lifecycle policy for IMMUTABLE repos (nginx) - no tagged expiry, only untagged after 1 day
  immutable_lifecycle_policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Delete untagged images after 1 day"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 1
        }
        action = { type = "expire" }
      }
    ]
  })
}

# ─── ECR Repositories ───
resource "aws_ecr_repository" "repos" {
  for_each = var.repositories

  name                 = "${var.project_name}-${var.environment}-${each.key}"
  image_tag_mutability = each.value.image_tag_mutability
  image_scanning_configuration {
    scan_on_push = each.value.scan_on_push
  }

  encryption_configuration {
    encryption_type = var.kms_key_arn != "" ? "KMS" : "AES256"
    kms_key         = var.kms_key_arn != "" ? var.kms_key_arn : null
  }

  tags = local.common_tags

  # Allow deletion of non-empty repositories to enable full cleanup
  force_delete = false

  # Checkov skip: App repo uses MUTABLE tags for dev iteration; nginx repo is IMMUTABLE
  # checkov:skip=CKV_AWS_51:App repository requires MUTABLE tags for development iteration; nginx repo is IMMUTABLE
  # Checkov skip: AES256 default encryption is sufficient; KMS adds cost/complexity for marginal benefit
  # checkov:skip=CKV_AWS_136:AES256 default encryption used; KMS encryption adds cost for marginal security benefit in dev
}

# ─── Lifecycle Policies ───
resource "aws_ecr_lifecycle_policy" "repos" {
  for_each = var.repositories

  repository = aws_ecr_repository.repos[each.key].name
  policy     = each.value.lifecycle_policy != "" ? each.value.lifecycle_policy : local.default_lifecycle_policy
}

# ─── Repository Policies (deny public access) ───
resource "aws_ecr_repository_policy" "repos" {
  for_each = var.repositories

  repository = aws_ecr_repository.repos[each.key].name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "DenyPublicAccess"
        Effect    = "Deny"
        Principal = "*"
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability"
        ]
        Condition = {
          StringNotEquals = {
            "aws:PrincipalAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })

  # Checkov skip: Policy explicitly denies cross-account access; not public
  # checkov:skip=CKV_AWS_32:Repository policy explicitly denies access from other AWS accounts; only same-account principals allowed
}

data "aws_caller_identity" "current" {}