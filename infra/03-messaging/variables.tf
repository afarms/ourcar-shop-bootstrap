variable "aws_region" {
  description = "Região AWS das filas e da chave KMS."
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

variable "visibility_timeout_seconds" {
  description = "Timeout de visibilidade aplicado às filas principais e DLQs."
  type        = number
  default     = 60
  nullable    = false

  validation {
    condition     = var.visibility_timeout_seconds == floor(var.visibility_timeout_seconds) && var.visibility_timeout_seconds >= 1 && var.visibility_timeout_seconds <= 43200
    error_message = "Informe um número inteiro entre 1 e 43200 segundos."
  }
}

variable "notification_lambda_timeout_seconds" {
  description = "Timeout configurado da Notification Lambda. A fila exige pelo menos seis vezes esse valor, considerando janela de lote zero."
  type        = number
  default     = 45
  nullable    = false

  validation {
    condition     = var.notification_lambda_timeout_seconds == floor(var.notification_lambda_timeout_seconds) && var.notification_lambda_timeout_seconds >= 1 && var.notification_lambda_timeout_seconds <= 900
    error_message = "Informe um número inteiro entre 1 e 900 segundos."
  }
}

variable "queue_retention_seconds" {
  description = "Retenção das mensagens nas filas principais."
  type        = number
  default     = 345600
  nullable    = false

  validation {
    condition     = var.queue_retention_seconds == floor(var.queue_retention_seconds) && var.queue_retention_seconds >= 60 && var.queue_retention_seconds <= 1209600
    error_message = "Informe um número inteiro entre 60 e 1209600 segundos."
  }
}

variable "dlq_retention_seconds" {
  description = "Retenção das mensagens nas DLQs."
  type        = number
  default     = 1209600
  nullable    = false

  validation {
    condition     = var.dlq_retention_seconds == floor(var.dlq_retention_seconds) && var.dlq_retention_seconds >= 60 && var.dlq_retention_seconds <= 1209600
    error_message = "Informe um número inteiro entre 60 e 1209600 segundos."
  }
}

variable "max_receive_count" {
  description = "Número de recebimentos antes de a mensagem ser encaminhada à DLQ."
  type        = number
  default     = 5
  nullable    = false

  validation {
    condition     = var.max_receive_count == floor(var.max_receive_count) && var.max_receive_count >= 1 && var.max_receive_count <= 1000
    error_message = "Informe um número inteiro entre 1 e 1000."
  }
}
