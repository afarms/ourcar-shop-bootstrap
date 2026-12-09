resource "aws_dynamodb_table" "saga" {
  name         = "ourcar-shop-saga-state"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "sagaId"

  attribute {
    name = "sagaId"
    type = "S"
  }

  attribute {
    name = "status"
    type = "S"
  }

  attribute {
    name = "paymentDeadline"
    type = "S"
  }

  global_secondary_index {
    name            = "status-paymentDeadline-index"
    hash_key        = "status"
    range_key       = "paymentDeadline"
    projection_type = "KEYS_ONLY"
  }

  ttl {
    attribute_name = "expiresAt"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.dynamodb.arn
  }
}

resource "aws_dynamodb_table" "notification" {
  name         = "ourcar-shop-notification-delivery"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "messageId"

  attribute {
    name = "messageId"
    type = "S"
  }

  ttl {
    attribute_name = "expiresAt"
    enabled        = true
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.dynamodb.arn
  }
}
