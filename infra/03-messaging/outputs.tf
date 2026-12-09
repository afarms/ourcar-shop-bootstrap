output "sqs_kms_key_arn" {
  description = "ARN da chave KMS das filas."
  value       = aws_kms_key.messaging.arn
}

output "sqs_kms_key_id" {
  description = "ID da chave KMS das filas."
  value       = aws_kms_key.messaging.key_id
}

output "queue_urls" {
  description = "URLs das filas principais, indexadas pelo nome da fila principal."
  value       = { for name, queue in aws_sqs_queue.main : name => queue.url }
}

output "queue_arns" {
  description = "ARNs das filas principais, indexadas pelo nome da fila principal."
  value       = { for name, queue in aws_sqs_queue.main : name => queue.arn }
}

output "dlq_urls" {
  description = "URLs das DLQs, indexadas pelo nome da fila principal."
  value       = { for name, queue in aws_sqs_queue.dlq : name => queue.url }
}

output "dlq_arns" {
  description = "ARNs das DLQs, indexadas pelo nome da fila principal."
  value       = { for name, queue in aws_sqs_queue.dlq : name => queue.arn }
}
