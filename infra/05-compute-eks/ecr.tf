locals {
  repositories = {
    register-service              = "ourcar-shop-register-service"
    ourcar-shop-inventory-service = "ourcar-shop-inventory-service"
    sales-service                 = "ourcar-shop-sales-service"
    orchestrator                  = "ourcar-shop-orchestrator"
    payment-service               = "ourcar-shop-payment-service"
  }
}

resource "aws_ecr_repository" "service" {
  # Retain published images while the deployment switches to the new repository.
  for_each = merge(local.repositories, { vehicle-inventory-service = "vehicle-inventory-service" })

  name                 = each.value
  image_tag_mutability = "IMMUTABLE"

  encryption_configuration {
    encryption_type = "AES256"
  }

  image_scanning_configuration {
    scan_on_push = true
  }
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
