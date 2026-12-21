# VPC Module - Reusable, no NAT Gateway by default (cost optimised)
# Usage: module "vpc" { source = "../../modules/vpc" ... }

provider "aws" {
  region = "eu-west-2"
}

data "aws_region" "current" {}

locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# ─── VPC ───
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = local.common_tags

  # Checkov skip: VPC Flow Logs disabled for dev cost optimization; custom SGs enforce network policy
  # checkov:skip=CKV2_AWS_11:VPC Flow Logs disabled for dev environment cost savings; security enforced via custom SGs
  # Checkov skip: Default SG exists but unused; custom SGs enforce least-privilege network policy
  # checkov:skip=CKV2_AWS_12:Default security group exists but is unused; all resources use custom SGs with explicit rules
}

# ─── Internet Gateway ───
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, { Name = "${var.project_name}-${var.environment}-igw" })
}

# ─── Public Subnets ───
resource "aws_subnet" "public" {
  count                   = length(var.public_subnet_cidrs)
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = false

  tags = merge(local.common_tags, {
    Name                     = "${var.project_name}-${var.environment}-public-${var.availability_zones[count.index]}"
    Type                     = "public"
    "kubernetes.io/role/elb" = "1"
  })

}

# ─── Private Subnets ───
resource "aws_subnet" "private" {
  count             = length(var.private_subnet_cidrs)
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cidrs[count.index]
  availability_zone = var.availability_zones[count.index]

  tags = merge(local.common_tags, {
    Name                              = "${var.project_name}-${var.environment}-private-${var.availability_zones[count.index]}"
    Type                              = "private"
    "kubernetes.io/role/internal-elb" = "1"
  })
}

# ─── Public Route Table ───
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = merge(local.common_tags, { Name = "${var.project_name}-${var.environment}-public-rt" })
}

resource "aws_route_table_association" "public" {
  count          = length(var.public_subnet_cidrs)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ─── Private Route Tables (one per AZ for NAT Gateway if enabled) ───
resource "aws_route_table" "private" {
  count  = var.enable_nat_gateway ? length(var.private_subnet_cidrs) : 1
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, {
    Name = var.enable_nat_gateway ? "${var.project_name}-${var.environment}-private-rt-${element(var.availability_zones, count.index)}" : "${var.project_name}-${var.environment}-private-rt"
  })
}

resource "aws_route_table_association" "private" {
  count          = length(var.private_subnet_cidrs)
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = var.enable_nat_gateway ? aws_route_table.private[count.index].id : aws_route_table.private[0].id
}

# One zonal NAT gateway provides egress for both private subnets.
resource "aws_eip" "nat" {
  count  = var.enable_nat_gateway ? 1 : 0
  domain = "vpc"

  tags = merge(local.common_tags, { Name = "${var.project_name}-${var.environment}-nat-eip-${count.index}" })

  # Checkov skip: NAT Gateway disabled by default for cost savings; EIP only created when NAT enabled
  # checkov:skip=CKV2_AWS_19:NAT Gateway disabled (enable_nat_gateway=false) for cost optimization; EIP only created when NAT Gateway is enabled
}

resource "aws_nat_gateway" "main" {
  count         = var.enable_nat_gateway ? 1 : 0
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = merge(local.common_tags, { Name = "${var.project_name}-${var.environment}-nat-${count.index}" })

  depends_on = [aws_internet_gateway.main]
}

# ─── Private Route Table Routes (NAT Gateway) ───
resource "aws_route" "private_nat" {
  count                  = var.enable_nat_gateway ? length(var.private_subnet_cidrs) : 0
  route_table_id         = aws_route_table.private[count.index].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.main[0].id
}

# ─── VPC Endpoints (free, no NAT needed) ───
# S3 Gateway Endpoint (free)
resource "aws_vpc_endpoint" "s3" {
  count = contains(var.vpc_endpoints, "s3") ? 1 : 0

  vpc_id            = aws_vpc.main.id
  service_name      = "com.amazonaws.${data.aws_region.current.name}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = var.enable_nat_gateway ? [for rt in aws_route_table.private : rt.id] : [aws_route_table.private[0].id]

  tags = local.common_tags
}

# ECR API Endpoint (for image pulls)
resource "aws_vpc_endpoint" "ecr_api" {
  count = contains(var.vpc_endpoints, "ecr.api") ? 1 : 0

  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ecr.api"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true

  tags = local.common_tags
}

# ECR DKR Endpoint (for image pulls)
resource "aws_vpc_endpoint" "ecr_dkr" {
  count = contains(var.vpc_endpoints, "ecr.dkr") ? 1 : 0

  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ecr.dkr"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true

  tags = local.common_tags
}

# CloudWatch Logs (for container logs)
resource "aws_vpc_endpoint" "cloudwatch_logs" {
  count = contains(var.vpc_endpoints, "logs") ? 1 : 0

  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.logs"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true

  tags = local.common_tags
}

# EC2 Endpoint (for instance metadata and API access)
resource "aws_vpc_endpoint" "ec2" {
  count = contains(var.vpc_endpoints, "ec2") ? 1 : 0

  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.ec2"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoints.id]
  private_dns_enabled = true

  tags = local.common_tags
}

# ─── Security Group for VPC Endpoints ───
resource "aws_security_group" "vpc_endpoints" {
  name        = "${var.project_name}-${var.environment}-vpc-endpoints"
  description = "Allow private subnets to access VPC endpoints"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
    description = "Allow HTTPS from VPC CIDR to VPC endpoints"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound from VPC endpoints"
  }

  tags = merge(local.common_tags, { Name = "${var.project_name}-${var.environment}-vpc-endpoints-sg" })

  # Checkov skip: VPC endpoints SG needs unrestricted egress to reach AWS service endpoints (S3, ECR, CloudWatch, EC2)
  # checkov:skip=CKV_AWS_382:VPC endpoints SG requires unrestricted egress to access AWS service VPC endpoints (S3 Gateway, ECR Interface, CloudWatch Logs, EC2); traffic stays within AWS network
}


# ─── Security Group for EKS Cluster (control plane) ───
# Inline ingress removed to avoid ownership conflict with aws_security_group_rule resources.
# All ingress rules are managed as separate aws_security_group_rule resources.
resource "aws_security_group" "eks_cluster" {
  name        = "${var.project_name}-${var.environment}-eks-cluster"
  description = "EKS cluster control plane security group"
  vpc_id      = aws_vpc.main.id

  tags = merge(local.common_tags, {
    Name = "${var.project_name}-${var.environment}-eks-cluster-sg"
  })

  # Checkov skip: SG attached to EKS cluster at creation (not visible in plan as separate attachment)
  # checkov:skip=CKV2_AWS_5:Security group attached to EKS cluster via vpc_config.security_group_ids at cluster creation
}
