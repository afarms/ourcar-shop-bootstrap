locals {
  name_prefix             = "ourcar-shop-${var.environment}"
  rds_publicly_accessible = coalesce(var.rds_publicly_accessible, !contains(["prod", "production"], lower(var.environment)))
  subnet_indexes          = { for index, az in var.availability_zones : az => index }
  cluster_tag             = "kubernetes.io/cluster/${var.eks_cluster_name}"
  public_subnet_ids       = [for az in var.availability_zones : aws_subnet.public[az].id]
  private_subnet_ids      = [for az in var.availability_zones : aws_subnet.private[az].id]
}
