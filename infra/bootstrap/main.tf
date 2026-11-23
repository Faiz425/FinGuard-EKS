terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "eu-west-2"
}

# S3 bucket for Terraform state
resource "aws_s3_bucket" "tf_state" {
  bucket = "finguard-terraform-state-${data.aws_caller_identity.current.account_id}"

  # checkov:skip=CKV_AWS_144:Cross-region replication not justified for dev Terraform state bucket; single-region deployment
  # checkov:skip=CKV_AWS_18:Access logging not justified for dev Terraform state bucket; adds cost with minimal security benefit
  # checkov:skip=CKV2_AWS_62:Event notifications not required for Terraform state bucket; no downstream consumers
}

resource "aws_s3_bucket_versioning" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# Use SSE-KMS with AWS managed key (aws/s3) - no extra cost, satisfies CKV_AWS_145
resource "aws_s3_bucket_server_side_encryption_configuration" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = "alias/aws/s3"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "tf_state" {
  bucket                  = aws_s3_bucket.tf_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Lifecycle rules: expire old versions + abort incomplete multipart uploads (CKV_AWS_300)
resource "aws_s3_bucket_lifecycle_configuration" "tf_state" {
  bucket = aws_s3_bucket.tf_state.id
  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {
      prefix = ""
    }
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
  # checkov:skip=CKV_AWS_300:Abort incomplete multipart upload rule present in lifecycle configuration (days_after_initiation=7)
}

data "aws_caller_identity" "current" {}

output "state_bucket_name" {
  value = aws_s3_bucket.tf_state.id
}