variable "project_name" {
  description = "Project name for resource naming"
  type        = string
  default     = "finguard"
}

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "dev"
}

variable "repositories" {
  description = "Map of repository names to configuration"
  type = map(object({
    image_tag_mutability = optional(string, "MUTABLE") # MUTABLE or IMMUTABLE
    scan_on_push         = optional(bool, true)
    lifecycle_policy     = optional(string, "") # JSON policy, empty = default
  }))
  default = {
    "app" = {
      image_tag_mutability = "MUTABLE"
      scan_on_push         = true
    }
    "nginx" = {
      image_tag_mutability = "IMMUTABLE"
      scan_on_push         = true
    }
  }
}

variable "kms_key_arn" {
  description = "KMS key ARN for encryption (empty = AWS managed)"
  type        = string
  default     = ""
}
