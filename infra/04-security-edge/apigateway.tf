locals {
  auth_issuer = "${aws_apigatewayv2_api.this.api_endpoint}/api/v1/auth"

  public_routes = toset([
    "POST /api/v1/buyers",
    "POST /api/v1/auth/confirm",
    "POST /api/v1/auth/login",
    "POST /api/v1/auth/resend-confirmation",
    "POST /api/v1/auth/password-reset/request",
    "POST /api/v1/auth/password-reset/confirm",
    "GET /api/v1/auth/.well-known/openid-configuration",
    "GET /api/v1/auth/.well-known/jwks.json",
    "POST /api/v1/webhooks/payments",
    "GET /docs/register/{proxy+}",
    "GET /docs/inventory/{proxy+}",
    "GET /docs/sales/{proxy+}",
    "GET /docs/payment/{proxy+}",
  ])

  authenticated_routes = toset([
    "GET /api/v1/buyers/{id}",
    "PUT /api/v1/buyers/{id}",
    "GET /api/v1/vehicle-models",
    "GET /api/v1/vehicle-models/{id}",
    "POST /api/v1/vehicle-models",
    "GET /api/v1/vehicle-units",
    "GET /api/v1/vehicle-units/{id}",
    "POST /api/v1/vehicle-units",
    "PATCH /api/v1/vehicle-units/{id}",
    "POST /api/v1/orders",
    "GET /api/v1/orders/{id}",
    "POST /api/v1/orders/{id}/cancel",
    "PATCH /api/v1/orders/{id}/pickup",
  ])

  ingress_enabled = var.eks_ingress_listener_arn != null
}

resource "aws_apigatewayv2_api" "this" {
  name          = "ourcar-shop-http-api"
  protocol_type = "HTTP"

  dynamic "cors_configuration" {
    for_each = length(var.cors_allowed_origins) > 0 ? [var.cors_allowed_origins] : []

    content {
      allow_origins = cors_configuration.value
      allow_methods = ["GET", "POST", "PUT", "PATCH", "OPTIONS"]
      allow_headers = ["authorization", "content-type", "idempotency-key"]
    }
  }
}

resource "aws_cloudwatch_log_group" "http_api" {
  name              = "/aws/apigateway/ourcar-shop-http-api"
  retention_in_days = 7
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.this.id
  name        = "$default"
  auto_deploy = true

  dynamic "route_settings" {
    for_each = local.ingress_enabled ? toset([
      "POST /api/v1/buyers",
      "POST /api/v1/auth/login",
      "POST /api/v1/auth/confirm",
      "POST /api/v1/auth/resend-confirmation",
      "POST /api/v1/auth/password-reset/request",
      "POST /api/v1/auth/password-reset/confirm",
    ]) : toset([])

    content {
      route_key              = route_settings.value
      throttling_burst_limit = 10
      throttling_rate_limit  = 5
    }
  }

  depends_on = [aws_apigatewayv2_route.public]

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.http_api.arn
    format = jsonencode({
      request_id      = "$context.requestId"
      route_key       = "$context.routeKey"
      status          = "$context.status"
      response_length = "$context.responseLength"
    })
  }
}

resource "aws_apigatewayv2_authorizer" "jwt" {
  api_id           = aws_apigatewayv2_api.this.id
  name             = "ourcar-shop-register-jwt"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    issuer   = local.auth_issuer
    audience = ["ourcar-shop-api"]
  }
}

resource "aws_apigatewayv2_vpc_link" "this" {
  name               = "ourcar-shop-vpc-link"
  subnet_ids         = data.terraform_remote_state.network.outputs.private_subnet_ids
  security_group_ids = [data.terraform_remote_state.network.outputs.vpc_link_security_group_id]
}

resource "aws_apigatewayv2_integration" "ingress" {
  count = local.ingress_enabled ? 1 : 0

  api_id                 = aws_apigatewayv2_api.this.id
  integration_type       = "HTTP_PROXY"
  integration_method     = "ANY"
  integration_uri        = var.eks_ingress_listener_arn
  connection_type        = "VPC_LINK"
  connection_id          = aws_apigatewayv2_vpc_link.this.id
  payload_format_version = "1.0"

  request_parameters = {
    "overwrite:path" = "$request.path"
  }
}

resource "aws_apigatewayv2_route" "public" {
  for_each = local.ingress_enabled ? local.public_routes : toset([])

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.key
  authorization_type = "NONE"
  target             = "integrations/${aws_apigatewayv2_integration.ingress[0].id}"
}

resource "aws_apigatewayv2_route" "authenticated" {
  for_each = local.ingress_enabled ? local.authenticated_routes : toset([])

  api_id             = aws_apigatewayv2_api.this.id
  route_key          = each.key
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.jwt.id
  target             = "integrations/${aws_apigatewayv2_integration.ingress[0].id}"
}
