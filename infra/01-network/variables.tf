variable "aws_region" {
  description = "Região AWS da VPC."
  type        = string
  nullable    = false
}

variable "environment" {
  description = "Ambiente usado nos nomes e nas tags."
  type        = string
  nullable    = false
}

variable "eks_cluster_name" {
  description = "Nome do cluster EKS usado nas tags das subnets."
  type        = string
  nullable    = false
}

variable "availability_zones" {
  description = "Duas zonas distintas da região. O NAT Gateway fica na primeira."
  type        = list(string)
  nullable    = false

  validation {
    condition     = length(var.availability_zones) == 2 && length(distinct(var.availability_zones)) == 2
    error_message = "Informe exatamente duas zonas de disponibilidade distintas."
  }
}

variable "vpc_cidr_block" {
  description = "CIDR IPv4 canônico da VPC, com prefixo entre /16 e /24."
  type        = string
  default     = "10.0.0.0/16"
  nullable    = false

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr_block)) && can(regex("/(1[6-9]|2[0-4])$", var.vpc_cidr_block)) && try(cidrsubnet(var.vpc_cidr_block, 0, 0) == var.vpc_cidr_block, false)
    error_message = "Informe um CIDR IPv4 canônico com prefixo entre /16 e /24."
  }
}

variable "rds_publicly_accessible" {
  description = "Usa subnets públicas no RDS e habilita a lista administrativa. O padrão é false em prod e production."
  type        = bool
  default     = null
}

variable "db_admin_allowed_cidrs" {
  description = "IPv4 administrativos /32 com acesso ao PostgreSQL no modo público."
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for cidr in var.db_admin_allowed_cidrs :
      try(cidr != "0.0.0.0/0" && endswith(cidr, "/32") && can(cidrnetmask(cidr)), false)
    ])
    error_message = "Use apenas CIDRs IPv4 /32 válidos. O CIDR 0.0.0.0/0 é proibido."
  }
}
