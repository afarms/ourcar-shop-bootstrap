variable "aws_region" {
  description = "Região AWS do estado e das stacks."
  type        = string
  nullable    = false
}

variable "environment" {
  description = "Ambiente único da infraestrutura."
  type        = string
  nullable    = false

  validation {
    condition     = var.environment == "prod"
    error_message = "Esta stack usa o ambiente prod."
  }
}

variable "state_bucket" {
  description = "Bucket de state definido no arquivo compartilhado de ambientes."
  type        = string
  nullable    = false
}

variable "eks_kubernetes_version" {
  description = "Versão minor do Kubernetes para o EKS."
  type        = string
  default     = "1.35"
  nullable    = false
}

variable "endpoint_public_access" {
  description = "Habilita o endpoint público mesmo sem uma lista de IPv4 /32. O endpoint privado permanece ativo."
  type        = bool
  default     = false
  nullable    = false
}

variable "eks_public_access_cidrs" {
  description = "IPv4 /32 autorizados no endpoint público. Uma lista preenchida habilita e restringe o endpoint público."
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for cidr in var.eks_public_access_cidrs :
      try(endswith(cidr, "/32") && can(cidrnetmask(cidr)), false)
    ])
    error_message = "Informe somente CIDRs IPv4 /32 válidos."
  }
}

variable "node_instance_types" {
  description = "Tipos de instâncias x86_64 para o node group AL2023."
  type        = list(string)
  default     = ["t3.medium"]
  nullable    = false

  validation {
    condition     = length(var.node_instance_types) > 0
    error_message = "Informe pelo menos um tipo de instância."
  }
}

variable "node_capacity_type" {
  description = "Modelo de capacidade do node group."
  type        = string
  default     = "ON_DEMAND"
  nullable    = false

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "Escolha ON_DEMAND ou SPOT."
  }
}

variable "ses_sender_email" {
  description = "E-mail real do remetente, a verificar pelo link enviado pelo SES."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.ses_sender_email))
    error_message = "Informe um endereço de e-mail válido."
  }
}

variable "notification_consumer_enabled" {
  description = "Ativa o gatilho após publicar o código funcional da Lambda e validar o SES."
  type        = bool
  default     = false
  nullable    = false
}
