output "vpc_id" {
  description = "ID da VPC."
  value       = aws_vpc.main.id
}

output "vpc_cidr_block" {
  description = "CIDR IPv4 da VPC."
  value       = aws_vpc.main.cidr_block
}

output "public_subnet_ids" {
  description = "IDs das subnets públicas na ordem das AZs."
  value       = local.public_subnet_ids
}

output "private_subnet_ids" {
  description = "IDs das subnets privadas na ordem das AZs."
  value       = local.private_subnet_ids
}

output "rds_subnet_ids" {
  description = "IDs das subnets do RDS conforme o modo de acesso."
  value       = local.rds_publicly_accessible ? local.public_subnet_ids : local.private_subnet_ids
}

output "eks_nodes_security_group_id" {
  description = "ID do Security Group eks_nodes."
  value       = aws_security_group.eks_nodes_sg.id
}

output "vpc_link_security_group_id" {
  description = "ID do Security Group vpc_link."
  value       = aws_security_group.vpc_link_sg.id
}

output "rds_security_group_id" {
  description = "ID do Security Group rds."
  value       = aws_security_group.rds_sg.id
}
