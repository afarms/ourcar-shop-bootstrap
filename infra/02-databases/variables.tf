variable "aws_region" {
  description = "Região AWS da rede, do bucket de state e dos bancos."
  type        = string
  nullable    = false
}

variable "environment" {
  description = "Ambiente da infraestrutura."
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

variable "rds_publicly_accessible" {
  description = "Habilita acesso público temporário ao RDS. Deve coincidir com 01-network."
  type        = bool
  default     = false
  nullable    = false
}
