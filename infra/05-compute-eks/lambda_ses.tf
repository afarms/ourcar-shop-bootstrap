locals {
  notification_lambda_name = "ourcar-shop-notification-lambda"
  notification_queue_arn   = local.messaging.queue_arns["notification-command-queue"]
}

resource "aws_ses_email_identity" "sender" {
  email = var.ses_sender_email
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
    Statement = [
      {
        Effect   = "Allow"
        Action   = local.sqs_consumer_actions
        Resource = local.notification_queue_arn
      },
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = local.messaging.sqs_kms_key_arn
        Condition = {
          StringEquals = {
            "kms:ViaService"                         = local.sqs_kms_via_service
            "kms:EncryptionContext:aws:sqs:queuearn" = local.notification_queue_arn
          }
        }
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
        Action   = ["ses:SendEmail", "ses:SendRawEmail"]
        Resource = aws_ses_email_identity.sender.arn
        Condition = {
          StringEquals = { "ses:FromAddress" = aws_ses_email_identity.sender.email }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.notification.arn}:log-stream:*"
      }
    ]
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
  timeout          = 10
  filename         = data.archive_file.notification.output_path
  source_code_hash = data.archive_file.notification.output_base64sha256

  environment {
    variables = {
      NOTIFICATION_TABLE_NAME = local.databases.dynamodb_notification_table_name
      SES_SENDER_EMAIL        = aws_ses_email_identity.sender.email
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
  enabled                 = var.notification_consumer_enabled
  function_response_types = ["ReportBatchItemFailures"]

  depends_on = [aws_iam_role_policy.notification]
}
