locals {
  notification_lambda_name = "ourcar-shop-notification-lambda"
  notification_queue_arn   = local.messaging.queue_arns["notification-command-queue"]
}

data "aws_secretsmanager_secret" "smtp" {
  name = "ourcar-shop/prod/notification-smtp"
}

# Read metadata only. The applications fetch the current value at runtime.
locals {
  smtp_access = concat([{
    Effect   = "Allow"
    Action   = ["secretsmanager:GetSecretValue"]
    Resource = data.aws_secretsmanager_secret.smtp.arn
    }], data.aws_secretsmanager_secret.smtp.kms_key_id == null || data.aws_secretsmanager_secret.smtp.kms_key_id == "" ? [] : [{
    Effect   = "Allow"
    Action   = ["kms:Decrypt"]
    Resource = data.aws_secretsmanager_secret.smtp.kms_key_id
    Condition = {
      StringEquals = {
        "kms:ViaService"                  = "secretsmanager.${var.aws_region}.${data.aws_partition.current.dns_suffix}"
        "kms:EncryptionContext:SecretARN" = data.aws_secretsmanager_secret.smtp.arn
      }
    }
  }])
}

resource "aws_cloudwatch_log_group" "notification" {
  name              = "/aws/lambda/${local.notification_lambda_name}"
  retention_in_days = 7
}

resource "aws_iam_role" "notification" {
  name = local.notification_lambda_name
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "notification" {
  name = "notification-delivery"
  role = aws_iam_role.notification.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Effect   = "Allow"
        Action   = local.sqs_consumer_actions
        Resource = local.notification_queue_arn
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
        Resource = local.databases.dynamodb_notification_table_arn
      },
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = local.databases.dynamodb_kms_key_arn
        Condition = {
          StringEquals = {
            "kms:ViaService"                               = local.dynamodb_kms_via_service
            "kms:EncryptionContext:aws:dynamodb:tableName" = local.databases.dynamodb_notification_table_name
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.notification.arn}:log-stream:*"
      }
    ], local.sqs_kms_statements, local.smtp_access)
  })
}

data "archive_file" "notification" {
  type        = "zip"
  source_file = "${path.module}/lambda/handler.py"
  output_path = "${path.module}/.terraform/notification-lambda.zip"
}

resource "aws_lambda_function" "notification" {
  function_name    = local.notification_lambda_name
  role             = aws_iam_role.notification.arn
  runtime          = "python3.13"
  handler          = "handler.handler"
  timeout          = 45
  filename         = data.archive_file.notification.output_path
  source_code_hash = data.archive_file.notification.output_base64sha256

  environment {
    variables = {
      NOTIFICATION_TABLE_NAME = local.databases.dynamodb_notification_table_name
      SMTP_SECRET_ID          = data.aws_secretsmanager_secret.smtp.name
      AWS_REGION_NAME         = var.aws_region
    }
  }

  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }

  depends_on = [aws_iam_role_policy.notification]
}

resource "aws_lambda_event_source_mapping" "notification" {
  event_source_arn        = local.notification_queue_arn
  function_name           = aws_lambda_function.notification.arn
  batch_size              = 1
  enabled                 = var.notification_consumer_enabled
  function_response_types = ["ReportBatchItemFailures"]

  depends_on = [aws_iam_role_policy.notification]
}
