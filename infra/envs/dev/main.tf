terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    bucket         = "finguard-terraform-state-113462084471"
    key            = "envs/dev/terraform.tfstate"
    region         = "eu-west-2"
    encrypt        = true
    use_lockfile   = true
  }
}

provider "aws" {
  region = "eu-west-2"
}

module "vpc" {
  source        = "../../modules/vpc"
  project_name  = "finguard"
  environment   = "dev"
}

# Outputs for other modules to consume
output "vpc_id" {
  value = module.vpc.vpc_id
}

output "vpc_cidr" {
  value = module.vpc.vpc_cidr
}

output "private_subnet_ids" {
  value = module.vpc.private_subnet_ids
}

output "public_subnet_ids" {
  value = module.vpc.public_subnet_ids
}

output "security_group_eks_cluster_id" {
  value = module.vpc.security_group_eks_cluster_id
}

output "security_group_eks_nodes_id" {
  value = module.vpc.security_group_eks_nodes_id
}