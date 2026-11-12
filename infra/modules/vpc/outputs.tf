output "vpc_id" {
  value       = aws_vpc.main.id
  description = "VPC ID"
}

output "vpc_cidr" {
  value       = aws_vpc.main.cidr_block
  description = "VPC CIDR block"
}

output "vpc_arn" {
  value       = aws_vpc.main.arn
  description = "VPC ARN"
}

output "public_subnet_ids" {
  value       = aws_subnet.public[*].id
  description = "Public subnet IDs"
}

output "public_subnet_cidrs" {
  value       = aws_subnet.public[*].cidr_block
  description = "Public subnet CIDR blocks"
}

output "public_subnet_arns" {
  value       = aws_subnet.public[*].arn
  description = "Public subnet ARNs"
}

output "private_subnet_ids" {
  value       = aws_subnet.private[*].id
  description = "Private subnet IDs"
}

output "private_subnet_cidrs" {
  value       = aws_subnet.private[*].cidr_block
  description = "Private subnet CIDR blocks"
}

output "private_subnet_arns" {
  value       = aws_subnet.private[*].arn
  description = "Private subnet ARNs"
}

output "availability_zones" {
  value       = var.availability_zones
  description = "Availability zones used"
}

output "internet_gateway_id" {
  value       = aws_internet_gateway.main.id
  description = "Internet Gateway ID"
}

output "nat_gateway_ids" {
  value       = var.enable_nat_gateway ? aws_nat_gateway.main[*].id : []
  description = "NAT Gateway IDs (empty if disabled)"
}

output "nat_eip_ids" {
  value       = var.enable_nat_gateway ? aws_eip.nat[*].id : []
  description = "NAT Gateway Elastic IP IDs (empty if disabled)"
}

output "vpc_endpoint_s3_id" {
  value       = length(aws_vpc_endpoint.s3) > 0 ? aws_vpc_endpoint.s3[0].id : null
  description = "S3 Gateway VPC Endpoint ID"
}

output "vpc_endpoint_ecr_api_id" {
  value       = length(aws_vpc_endpoint.ecr_api) > 0 ? aws_vpc_endpoint.ecr_api[0].id : null
  description = "ECR API Interface VPC Endpoint ID"
}

output "vpc_endpoint_ecr_dkr_id" {
  value       = length(aws_vpc_endpoint.ecr_dkr) > 0 ? aws_vpc_endpoint.ecr_dkr[0].id : null
  description = "ECR DKR Interface VPC Endpoint ID"
}

output "vpc_endpoint_cloudwatch_logs_id" {
  value       = length(aws_vpc_endpoint.cloudwatch_logs) > 0 ? aws_vpc_endpoint.cloudwatch_logs[0].id : null
  description = "CloudWatch Logs Interface VPC Endpoint ID"
}

output "security_group_vpc_endpoints_id" {
  value       = aws_security_group.vpc_endpoints.id
  description = "VPC Endpoints Security Group ID"
}

output "security_group_eks_cluster_id" {
  value       = aws_security_group.eks_cluster.id
  description = "EKS Cluster Security Group ID"
}

output "security_group_eks_nodes_id" {
  value       = aws_security_group.eks_nodes.id
  description = "EKS Worker Nodes Security Group ID"
}