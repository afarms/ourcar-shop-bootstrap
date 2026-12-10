# 04-security-edge

Esta stack cria o Cognito User Pool, o App Client público, os grupos `CUSTOMER` e `ADMIN`, a HTTP API, o authorizer JWT e o VPC Link. A API tem um estágio `$default` com logs estruturados no CloudWatch por sete dias. Os logs registram ID da requisição, chave da rota, status e tamanho da resposta.

## Terraform

Aplique primeiro `01-network`. Inicialize o backend com o script abaixo e use a região real do bucket. O arquivo compartilhado fornece o mesmo `state_bucket` ao remote state da rede em `01-network/terraform.tfstate`.

Use o arquivo compartilhado de ambiente `environments/prod.tfvars` na raiz do repositório. Se precisar criá-lo, copie o exemplo da pasta `environments`.

```powershell
..\Initialize-Backend.ps1 -Stack 04-security-edge -Region us-east-1
terraform plan "-var-file=../../environments/prod.tfvars" "-var-file=prod.tfvars" "-var-file=../../environments/state.tfvars.json" -out=security-edge.tfplan
terraform apply security-edge.tfplan
```

Para chamadas de um frontend no navegador, defina `cors_allowed_origins` com as origens autorizadas, incluindo o esquema e a porta, se houver. A política permite os métodos da API e os headers `Authorization`, `Content-Type` e `Idempotency-Key`.

## Consumo pela fase 1.6

Em `05-compute-eks`, leia os outputs desta stack via `terraform_remote_state` S3 com a chave `04-security-edge/terraform.tfstate`. Use `cognito_issuer_url` e `cognito_app_client_id` na configuração de validação JWT dos serviços. Use `cognito_user_pool_id` e `cognito_user_pool_arn` na configuração do Register e nas políticas IAM das operações administrativas autorizadas. Os outputs `cognito_groups` e `http_api_endpoint` fornecem os nomes dos grupos e a URL base da API.

1. Aplique esta stack com `eks_ingress_listener_arn = null`. O VPC Link usa as subnets privadas e o SG definidos na rede. A API fica sem rotas de aplicação nesse estado.
2. Após aplicar `05-compute-eks`, publique o Service do ingress HTTP privado. Use o DNS retornado pelo Service para localizar o load balancer e consultar o ARN do listener na porta 80, conforme o [procedimento de compute](../05-compute-eks/README.md#service-accounts-e-ingress).
3. Após a criação do ingress, preencha `eks_ingress_listener_arn` no `terraform.tfvars` da stack de borda e reaplique. A integração é `HTTP_PROXY` via VPC Link e encaminha o path original ao ingress. Para desmontar o EKS, primeiro retorne o valor a `null` e reaplique esta stack para remover as rotas e a integração. [Integrações privadas de HTTP API](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-private.html)

## Autenticação e rotas

- O Cognito verifica o e-mail no cadastro, mantém o atributo obrigatório e imutável e usa e-mail verificado na recuperação de conta. Atribua grupos por operação administrativa autorizada. O fluxo `ADMIN_USER_PASSWORD_AUTH` exige IAM e é destinado ao backend.
- O authorizer valida o JWT de acordo com o issuer e a audiência do App Client. Os microsserviços verificam o tipo de token, as claims exigidas e os grupos `CUSTOMER` ou `ADMIN`, além de aplicar as regras de propriedade pelo `sub`. No Sales, exija `email_verified = true` antes de usar a claim `email` na SAGA. [Validação JWT em HTTP APIs](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-jwt-authorizer.html)
- `POST /api/v1/buyers` e `POST /api/v1/webhooks/payments` são públicas no API Gateway. O Payment deve autenticar o webhook do gateway mock, verificar sua integridade e impedir replay.
- As rotas de veículos e pedidos são explícitas e exigem JWT. Alterações de catálogo e retirada exigem `ADMIN` nos serviços. Criação e cancelamento de pedidos exigem `CUSTOMER` e validação de propriedade. A edição de marca, modelo e ano via API ocorre pela unidade em `PATCH /api/v1/vehicle-units/{id}`.
