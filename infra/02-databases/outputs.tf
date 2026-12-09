output "rds_endpoint" {
  description = "Endpoint do RDS com porta."
  value       = aws_db_instance.postgres.endpoint
}

output "rds_address" {
  description = "Hostname DNS do RDS."
  value       = aws_db_instance.postgres.address
}

output "rds_port" {
  description = "Porta do RDS."
  value       = aws_db_instance.postgres.port
}

output "rds_instance_id" {
  description = "Identificador da instância RDS."
  value       = aws_db_instance.postgres.identifier
}

output "rds_kms_key_arn" {
  description = "ARN da chave KMS do RDS."
  value       = aws_kms_key.rds.arn
}

output "rds_master_secret_arn" {
  description = "ARN do segredo do usuário master gerenciado pelo RDS."
  value       = aws_db_instance.postgres.master_user_secret[0].secret_arn
}

output "dynamodb_saga_table_name" {
  description = "Nome da tabela de estado da SAGA."
  value       = aws_dynamodb_table.saga.name
}

output "dynamodb_saga_table_arn" {
  description = "ARN da tabela de estado da SAGA."
  value       = aws_dynamodb_table.saga.arn
}

output "dynamodb_notification_table_name" {
  description = "Nome da tabela de deduplicação de notificações."
  value       = aws_dynamodb_table.notification.name
}

output "dynamodb_notification_table_arn" {
  description = "ARN da tabela de deduplicação de notificações."
  value       = aws_dynamodb_table.notification.arn
}

output "dynamodb_kms_key_arn" {
  description = "ARN da chave KMS das tabelas DynamoDB."
  value       = aws_kms_key.dynamodb.arn
}
