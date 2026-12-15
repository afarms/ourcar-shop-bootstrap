# 04-security-edge

Esta stack define a HTTP API, o authorizer JWT do Register e o VPC Link. O estágio `$default` usa logs de acesso no CloudWatch.

## Terraform

Aplique primeiro `01-network`. Inicialize o backend com o script abaixo e use a região real do bucket. O arquivo compartilhado fornece o mesmo `state_bucket` ao remote state da rede em `01-network/terraform.tfstate`.

Use o arquivo compartilhado de ambiente `environments/prod.tfvars` na raiz do repositório. Se precisar criá-lo, copie o exemplo da pasta `environments`.

```powershell
..\Initialize-Backend.ps1 -Stack 04-security-edge -Region us-east-1
terraform plan "-var-file=../../environments/prod.tfvars" "-var-file=prod.tfvars" "-var-file=../../environments/state.tfvars.json" -out=security-edge.tfplan
terraform apply security-edge.tfplan
```

Para chamadas de um frontend no navegador, defina `cors_allowed_origins` com as origens autorizadas, incluindo o esquema e a porta, se houver. A política permite os métodos da API e os headers `Authorization`, `Content-Type` e `Idempotency-Key`.

## Integração com EKS

O output `http_api_endpoint` é a URL base da API. O issuer é essa URL seguida de `/api/v1/auth`. O CD do Bootstrap usa esse output para configurar os serviços.

1. Aplique esta stack com `eks_ingress_listener_arn = null`. O VPC Link usa as subnets privadas e o SG definidos na rede. A API fica sem rotas de aplicação nesse estado.
2. Após aplicar `05-compute-eks`, publique o Ingress `ourcar-shop-internal`. Use o DNS retornado pelo Ingress para localizar o load balancer e consultar o ARN do listener na porta 80, conforme o [procedimento de compute](../05-compute-eks/README.md#service-accounts-e-ingress).
3. Após a criação do ingress, preencha `eks_ingress_listener_arn` no `terraform.tfvars` da stack de borda e reaplique. A integração é `HTTP_PROXY` via VPC Link e encaminha o path original ao ingress. Para desmontar o EKS, primeiro retorne o valor a `null` e reaplique esta stack para remover as rotas e a integração. [Integrações privadas de HTTP API](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-private.html)

## Autenticação e rotas

- O Register valida a senha com Argon2id, envia códigos de recuperação por SMTP e emite access tokens RS256. O authorizer valida a assinatura com o JWKS público do Register e a audiência `ourcar-shop-api`. Os serviços validam as permissões `CUSTOMER` e `ADMIN` e a propriedade pelo `sub`. [Validação JWT em HTTP APIs](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-jwt-authorizer.html)
- `POST /api/v1/buyers` e `POST /api/v1/webhooks/payments` são públicas no API Gateway. O Payment deve autenticar o webhook do gateway mock, verificar sua integridade e impedir replay.
- As rotas de veículos e pedidos são explícitas e exigem JWT. Alterações de catálogo e retirada exigem `ADMIN` nos serviços. Criação e cancelamento de pedidos exigem `CUSTOMER` e validação de propriedade. A edição de marca, modelo e ano via API ocorre pela unidade em `PATCH /api/v1/vehicle-units/{id}`.
