output "ecr_repository_urls" {
  description = "URLs dos repositórios, indexadas pelo nome do serviço."
  value       = { for name, repository in aws_ecr_repository.service : name => repository.repository_url }
}

output "eks_cluster_name" {
  description = "Nome do cluster EKS."
  value       = aws_eks_cluster.this.name
}

output "eks_cluster_endpoint" {
  description = "Endpoint da API Kubernetes."
  value       = aws_eks_cluster.this.endpoint
}

output "eks_oidc_provider_arn" {
  description = "ARN do provedor OIDC usado pelo IRSA."
  value       = aws_iam_openid_connect_provider.eks.arn
}

output "irsa_role_arns" {
  description = "ARNs das roles IRSA dos microsserviços."
  value       = { for name in keys(local.repositories) : name => aws_iam_role.irsa[name].arn }
}

output "notification_lambda_name" {
  description = "Nome da Notification Lambda."
  value       = aws_lambda_function.notification.function_name
}

output "notification_lambda_arn" {
  description = "ARN da Notification Lambda."
  value       = aws_lambda_function.notification.arn
}

output "ses_sender_email" {
  description = "E-mail de envio associado à identidade SES."
  value       = aws_ses_email_identity.sender.email
}

output "ingress_frontend_security_group_id" {
  description = "Security Group a associar ao load balancer interno."
  value       = aws_security_group.ingress_frontend.id
}

output "cognito_issuer_url" {
  description = "Emissor Cognito usado pelos microsserviços."
  value       = local.edge.cognito_issuer_url
}

output "cognito_app_client_id" {
  description = "Audiência Cognito usada pelos microsserviços."
  value       = local.edge.cognito_app_client_id
}
