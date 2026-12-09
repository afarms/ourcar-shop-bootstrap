data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  account_id     = data.aws_caller_identity.current.account_id
  partition      = data.aws_partition.current.partition
  sqs_arn_prefix = "arn:${local.partition}:sqs:${var.aws_region}:${local.account_id}"
}

data "aws_iam_policy_document" "messaging_key" {
  statement {
    sid       = "EnableAccountAdministrationAndIAMDelegation"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid       = "AllowSQSForMessagingQueues"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["sqs.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values = flatten([
        for name in local.queue_names : [
          "${local.sqs_arn_prefix}:${name}",
          "${local.sqs_arn_prefix}:${name}-dlq",
        ]
      ])
    }
  }
}

resource "aws_kms_key" "messaging" {
  description             = "Criptografia SQS do ourcar-shop"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.messaging_key.json
}

resource "aws_kms_alias" "messaging" {
  name          = "alias/ourcar-shop-messaging"
  target_key_id = aws_kms_key.messaging.key_id
}
