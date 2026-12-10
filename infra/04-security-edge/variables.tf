variable "aws_region" {
  description = "Região AWS da rede, do bucket de state e da stack."
  type        = string
  nullable    = false
}

variable "environment" {
  description = "Ambiente único do ourcar-shop."
  type        = string
  nullable    = false

  validation {
    condition     = var.environment == "prod"
    error_message = "Esta stack usa o ambiente prod."
  }
}

variable "state_bucket" {
  description = "Bucket de state do bootstrap, o mesmo informado ao backend S3."
  type        = string
  nullable    = false
}

variable "cors_allowed_origins" {
  description = "Origens permitidas para o frontend. Uma lista vazia desabilita o CORS."
  type        = set(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for origin in var.cors_allowed_origins :
      can(regex("^https?://[A-Za-z0-9.-]+(:[0-9]+)?$", origin))
    ])
    error_message = "Informe origens HTTP ou HTTPS explícitas, sem wildcard, caminho ou barra final."
  }
}

variable "eks_ingress_listener_arn" {
  description = "ARN do listener HTTP do ingress privado do EKS. Null desativa a integração e as rotas."
  type        = string
  default     = null

  validation {
    condition = var.eks_ingress_listener_arn == null || can(regex(
      "^arn:[^:]+:elasticloadbalancing:[^:]+:[0-9]{12}:listener/(app|net)/[^/]+/[0-9a-f]+/[0-9a-f]+$",
      var.eks_ingress_listener_arn
    ))
    error_message = "Informe o ARN de um listener de ALB ou NLB, ou null."
  }
}
