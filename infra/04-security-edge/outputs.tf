output "auth_issuer_url" {
  description = "Emissor JWT do Register."
  value       = local.auth_issuer
}

output "http_api_id" {
  description = "ID da HTTP API."
  value       = aws_apigatewayv2_api.this.id
}

output "http_api_endpoint" {
  description = "URL base da HTTP API."
  value       = aws_apigatewayv2_api.this.api_endpoint
}

output "http_api_execution_arn" {
  description = "ARN de execução da HTTP API."
  value       = aws_apigatewayv2_api.this.execution_arn
}

output "jwt_authorizer_id" {
  description = "ID do authorizer JWT."
  value       = aws_apigatewayv2_authorizer.jwt.id
}

output "vpc_link_id" {
  description = "ID do VPC Link."
  value       = aws_apigatewayv2_vpc_link.this.id
}
