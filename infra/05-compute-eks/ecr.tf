locals {
  repositories = {
    register-service  = "ourcar-shop-register-service"
    inventory-service = "ourcar-shop-inventory-service"
    sales-service     = "ourcar-shop-sales-service"
    orchestrator      = "ourcar-shop-orchestrator"
    payment-service   = "ourcar-shop-payment-service"
  }
}

resource "aws_ecr_repository" "service" {
  for_each = local.repositories

  name                 = each.value
  image_tag_mutability = "IMMUTABLE_WITH_EXCLUSION"

  image_tag_mutability_exclusion_filter {
    filter      = "latest"
    filter_type = "WILDCARD"
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  image_scanning_configuration {
    scan_on_push = true
  }
}

moved {
  from = aws_ecr_repository.service["ourcar-shop-inventory-service"]
  to   = aws_ecr_repository.service["inventory-service"]
}

moved {
  from = aws_ecr_lifecycle_policy.service["ourcar-shop-inventory-service"]
  to   = aws_ecr_lifecycle_policy.service["inventory-service"]
}

resource "aws_ecr_lifecycle_policy" "service" {
  for_each = aws_ecr_repository.service

  repository = each.value.name
  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Conservar as cinco imagens mais recentes"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 5
      }
      action = { type = "expire" }
    }]
  })
}
