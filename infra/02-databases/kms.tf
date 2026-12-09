resource "aws_kms_key" "rds" {
  description             = "Criptografia do RDS PostgreSQL do ourcar-shop"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_key" "dynamodb" {
  description             = "Criptografia das tabelas DynamoDB do ourcar-shop"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}
