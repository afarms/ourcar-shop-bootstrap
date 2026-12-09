variable "aws_region" {
  description = "Região AWS do bucket de state."
  type        = string
  nullable    = false
  default     = "us-east-1"
}

variable "environment" {
  description = "Ambiente do bucket de state."
  type        = string
  nullable    = false
}

variable "bucket_name" {
  description = "Nome globalmente único do bucket de state."
  type        = string
  nullable    = false
  default     = "ourcar-shop-terraforms"
}
