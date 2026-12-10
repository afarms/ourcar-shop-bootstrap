output "cognito_user_pool_id" {
  description = "ID do User Pool."
  value       = aws_cognito_user_pool.this.id
}

output "cognito_user_pool_arn" {
  description = "ARN do User Pool."
  value       = aws_cognito_user_pool.this.arn
}

output "cognito_user_pool_endpoint" {
  description = "Endpoint do User Pool sem o esquema HTTPS."
  value       = aws_cognito_user_pool.this.endpoint
}

output "cognito_issuer_url" {
  description = "URL do emissor JWT do Cognito."
  value       = local.cognito_issuer_url
}

output "cognito_app_client_id" {
  description = "ID do App Client público."
  value       = aws_cognito_user_pool_client.this.id
}

output "cognito_groups" {
  description = "Nomes dos grupos por chave lógica."
  value       = { for name, group in aws_cognito_user_group.this : name => group.name }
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
