resource "aws_sqs_queue" "main" {
  for_each = local.queue_names

  name                              = each.key
  fifo_queue                        = false
  kms_master_key_id                 = aws_kms_key.messaging.arn
  kms_data_key_reuse_period_seconds = 300
  receive_wait_time_seconds         = 20
  visibility_timeout_seconds        = var.visibility_timeout_seconds
  message_retention_seconds         = var.queue_retention_seconds

  lifecycle {
    precondition {
      condition     = each.key != local.notification_queue_name || var.visibility_timeout_seconds >= 6 * var.notification_lambda_timeout_seconds
      error_message = "O timeout de visibilidade da fila de notificação deve ser pelo menos seis vezes o timeout da Lambda."
    }
  }
}

resource "aws_sqs_queue" "dlq" {
  for_each = local.queue_names

  name                              = "${each.key}-dlq"
  fifo_queue                        = false
  kms_master_key_id                 = aws_kms_key.messaging.arn
  kms_data_key_reuse_period_seconds = 300
  visibility_timeout_seconds        = var.visibility_timeout_seconds
  message_retention_seconds         = var.dlq_retention_seconds

  lifecycle {
    precondition {
      condition     = var.dlq_retention_seconds > var.queue_retention_seconds
      error_message = "A retenção das DLQs deve superar a das filas principais."
    }
  }
}

resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  for_each = aws_sqs_queue.dlq

  queue_url = each.value.url
  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.main[each.key].arn]
  })
}

resource "aws_sqs_queue_redrive_policy" "main" {
  for_each = aws_sqs_queue.main

  queue_url = each.value.url
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq[each.key].arn
    maxReceiveCount     = var.max_receive_count
  })

  depends_on = [aws_sqs_queue_redrive_allow_policy.dlq]
}

resource "aws_sqs_queue_policy" "require_tls" {
  for_each = merge(aws_sqs_queue.main, {
    for name, queue in aws_sqs_queue.dlq : "${name}-dlq" => queue
  })

  queue_url = each.value.url
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "sqs:*"
      Resource  = each.value.arn
      Condition = {
        Bool = { "aws:SecureTransport" = "false" }
      }
    }]
  })
}
