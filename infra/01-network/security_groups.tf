resource "aws_security_group" "eks_nodes_sg" {
  name        = "${local.name_prefix}-eks-nodes"
  description = "EKS workloads with access to PostgreSQL"
  vpc_id      = aws_vpc.main.id
}

resource "aws_vpc_security_group_egress_rule" "eks_nodes_ipv4" {
  security_group_id = aws_security_group.eks_nodes_sg.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_security_group" "vpc_link_sg" {
  name        = "${local.name_prefix}-vpc-link"
  description = "API Gateway VPC Link to private ingress"
  vpc_id      = aws_vpc.main.id
}

resource "aws_vpc_security_group_egress_rule" "vpc_link_ingress" {
  for_each = toset(["80", "443"])

  security_group_id = aws_security_group.vpc_link_sg.id
  ip_protocol       = "tcp"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  cidr_ipv4         = aws_vpc.main.cidr_block
}

resource "aws_security_group" "rds_sg" {
  name        = "${local.name_prefix}-rds"
  description = "Restricted access to RDS PostgreSQL"
  vpc_id      = aws_vpc.main.id
}

resource "aws_vpc_security_group_ingress_rule" "rds_from_eks" {
  security_group_id            = aws_security_group.rds_sg.id
  referenced_security_group_id = aws_security_group.eks_nodes_sg.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "rds_from_admins" {
  for_each = local.rds_publicly_accessible ? var.db_admin_allowed_cidrs : toset([])

  security_group_id = aws_security_group.rds_sg.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 5432
  to_port           = 5432
}
