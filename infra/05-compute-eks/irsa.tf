data "aws_caller_identity" "current" {}

locals {
  sqs_consumer_actions = [
    "sqs:ChangeMessageVisibility",
    "sqs:DeleteMessage",
    "sqs:GetQueueAttributes",
    "sqs:GetQueueUrl",
    "sqs:ReceiveMessage",
  ]

  service_messaging = {
    inventory-service = {
      consume = "vehicle-inventory-command-queue"
      publish = ["orchestrator-command-queue"]
    }
    sales-service = {
      consume = "sales-command-queue"
      publish = ["orchestrator-command-queue"]
    }
    orchestrator = {
      consume = "orchestrator-command-queue"
      publish = keys(local.messaging.queue_arns)
    }
    payment-service = {
      consume = "payment-command-queue"
      publish = ["orchestrator-command-queue", "notification-command-queue"]
    }
  }

  irsa_subjects = merge(
    { for name in keys(local.repositories) : name => "system:serviceaccount:ourcar-shop:${name}" },
    {
      inventory-service            = "system:serviceaccount:ourcar-shop:ourcar-shop-inventory-service"
      aws-load-balancer-controller = "system:serviceaccount:kube-system:aws-load-balancer-controller"
    }
  )

  sqs_kms_via_service      = "sqs.${var.aws_region}.${data.aws_partition.current.dns_suffix}"
  dynamodb_kms_via_service = "dynamodb.${var.aws_region}.${data.aws_partition.current.dns_suffix}"
}

resource "aws_iam_role" "irsa" {
  for_each = local.irsa_subjects

  # Keep the existing Inventory role ARN when moving its Terraform address.
  name = "${local.cluster_name}-${each.key == "inventory-service" ? "vehicle-inventory-service" : each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.eks.arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.oidc_condition_host}:sub" = [each.value]
          "${local.oidc_condition_host}:aud" = "sts.amazonaws.com"
        }
      }
    }]
  })
}

moved {
  from = aws_iam_role.irsa["vehicle-inventory-service"]
  to   = aws_iam_role.irsa["ourcar-shop-inventory-service"]
}

moved {
  from = aws_iam_role.irsa["ourcar-shop-inventory-service"]
  to   = aws_iam_role.irsa["inventory-service"]
}

moved {
  from = aws_iam_role_policy.service_messaging["vehicle-inventory-service"]
  to   = aws_iam_role_policy.service_messaging["ourcar-shop-inventory-service"]
}

moved {
  from = aws_iam_role_policy.service_messaging["ourcar-shop-inventory-service"]
  to   = aws_iam_role_policy.service_messaging["inventory-service"]
}

resource "aws_iam_role_policy" "register" {
  name = "registration-email"
  role = aws_iam_role.irsa["register-service"].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["ses:SendEmail"]
      # SES also checks the recipient ARN when the recipient is a verified identity.
      Resource = "arn:${data.aws_partition.current.partition}:ses:${var.aws_region}:${data.aws_caller_identity.current.account_id}:identity/*"
      Condition = {
        StringEquals = { "ses:FromAddress" = aws_ses_email_identity.sender.email }
      }
    }]
  })
}

resource "aws_iam_role_policy" "service_messaging" {
  for_each = local.service_messaging

  name = "command-queues"
  role = aws_iam_role.irsa[each.key].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = local.sqs_consumer_actions
        Resource = local.messaging.queue_arns[each.value.consume]
      },
      {
        Effect   = "Allow"
        Action   = ["sqs:SendMessage", "sqs:GetQueueUrl"]
        Resource = [for name in each.value.publish : local.messaging.queue_arns[name]]
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt"]
        Resource = local.messaging.sqs_kms_key_arn
        Condition = {
          StringEquals = {
            "kms:ViaService"                         = local.sqs_kms_via_service
            "kms:EncryptionContext:aws:sqs:queuearn" = local.messaging.queue_arns[each.value.consume]
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource = local.messaging.sqs_kms_key_arn
        Condition = {
          StringEquals = {
            "kms:ViaService"                         = local.sqs_kms_via_service
            "kms:EncryptionContext:aws:sqs:queuearn" = [for name in each.value.publish : local.messaging.queue_arns[name]]
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "orchestrator_state" {
  name = "saga-state"
  role = aws_iam_role.irsa["orchestrator"].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "dynamodb:ConditionCheckItem",
          "dynamodb:DeleteItem",
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:Query",
          "dynamodb:UpdateItem",
        ]
        Resource = local.databases.dynamodb_saga_table_arn
      },
      {
        Effect   = "Allow"
        Action   = "dynamodb:Query"
        Resource = "${local.databases.dynamodb_saga_table_arn}/index/status-paymentDeadline-index"
      },
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = local.databases.dynamodb_kms_key_arn
        Condition = {
          StringEquals = {
            "kms:ViaService"                               = local.dynamodb_kms_via_service
            "kms:EncryptionContext:aws:dynamodb:tableName" = local.databases.dynamodb_saga_table_name
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "load_balancer_controller" {
  name = "aws-load-balancer-controller"
  role = aws_iam_role.irsa["aws-load-balancer-controller"].name

  # Upstream IAM policy for controller v2.14.1, paired with Helm chart 1.14.1.
  policy = file("${path.module}/policies/aws-load-balancer-controller.json")
}
