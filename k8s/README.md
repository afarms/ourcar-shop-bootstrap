# Manifests Kubernetes do ourcar-shop

A base Kustomize cria o namespace `ourcar-shop`, as ServiceAccounts IRSA, os ConfigMaps, os Deployments, os Services ClusterIP, os HPAs e o Ingress interno. Os manifests aguardam as imagens, os valores da infraestrutura e os Secrets do ambiente.

| Serviço | Porta | ServiceAccount e chave nos outputs de IRSA/ECR |
| --- | ---: | --- |
| Register | 8081 | `register-service` |
| Inventory | 8080 | `ourcar-shop-inventory-service` |
| Sales | 8082 | `sales-service` |
| Orchestrator | 8083 | `orchestrator` |
| Payment | 8084 | `payment-service` |

Todos os Deployments usam o usuário 10001, requests de 150m e 384 MiB, limites de 750m e 768 MiB e heap máximo de 60% do limite. O HPA começa com uma réplica, pode chegar a três e considera 70% do request de CPU e 512 MiB de memória média por pod. Esses valores são um ponto de partida para os nós `t3.medium`. CPU e memória disponíveis, conexões RDS e latência devem ser medidas no teste de carga, especialmente se vários serviços atingirem o máximo ao mesmo tempo. A liveness usa `/actuator/health/liveness`, a readiness usa `/actuator/health/readiness` e o startup permite cerca de 180 segundos. A readiness dos quatro serviços relacionais inclui o banco.

## Renderizar e aplicar

1. Provisione as stacks 01 a 05. Na inicialização da stack 04, deixe `EKS_INGRESS_LISTENER_ARN` vazio. Confirme que seu contexto aponta para o EKS correto e que a classe `alb`, AWS Load Balancer Controller e Metrics Server estão disponíveis.
2. A partir de `ourcar-shop-bootstrap`, renderize a base com `kubectl kustomize k8s/base`. Gere uma cópia em `k8s/rendered/`, que é ignorada pelo Git, e preencha os placeholders nela. Use a tabela abaixo para o preenchimento manual ou para orientar a Fase 4.4. Use tags imutáveis ou digests.
3. Crie o namespace e o ConfigMap do bundle CA do RDS. Os quatro Deployments montam a chave `global-bundle.pem` em `/etc/ourcar/rds/global-bundle.pem` e usam TLS `verify-full`.

   ```powershell
   kubectl apply -f k8s/base/namespace.yaml
   $rdsBundle = Join-Path ([IO.Path]::GetTempPath()) 'ourcar-rds-global-bundle.pem'
   Invoke-WebRequest -Uri 'https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem' -OutFile $rdsBundle
   kubectl -n ourcar-shop create configmap rds-ca --from-file="global-bundle.pem=$rdsBundle" --dry-run=client -o yaml |
     kubectl apply -f -
   ```

4. Crie os quatro Secrets no namespace. Use `examples/secrets.yaml.example` como referência de nomes e chaves. Injete `DB_PASSWORD` de cada usuário dedicado e `PAYMENT_WEBHOOK_SECRET` de um cofre autorizado. Se precisar de um arquivo intermediário, use uma pasta fora do repositório. O segredo mestre do RDS serve ao bootstrap dos bancos e usuários.
5. Antes de aplicar, verifique que o arquivo renderizado não contém `REPLACE_`, `registry.invalid` ou `replace-me`. Aplique o arquivo final e acompanhe `kubectl -n ourcar-shop get deployments,services,hpa,ingress`. O ALB usa as probes de readiness diretamente nos pods e encaminha os prefixos de compradores, catálogo e pedidos, os endpoints de autenticação e o webhook. O Orchestrator só tem Service ClusterIP.

| Placeholder | Origem |
| --- | --- |
| `registry.invalid/<serviço>:replace-me` | `05-compute-eks.ecr_repository_urls[<chave da tabela>]` e tag imutável ou digest |
| `REPLACE_IRSA_ROLE_ARN_*` | `05-compute-eks.irsa_role_arns[<chave da tabela>]` |
| `REPLACE_AWS_REGION` | Região AWS das stacks |
| `REPLACE_RDS_ADDRESS` | `02-databases.rds_address`, o DNS sem a porta. Ajuste `DB_PORT` se `rds_port` diferir de 5432. |
| `REPLACE_SAGA_STATE_TABLE_NAME` | `02-databases.dynamodb_saga_table_name` |
| `REPLACE_*_COMMAND_QUEUE_URL` | `03-messaging.queue_urls` pelas chaves `orchestrator-command-queue`, `vehicle-inventory-command-queue`, `sales-command-queue`, `payment-command-queue` e `notification-command-queue` |
| `REPLACE_COGNITO_USER_POOL_ID` e `REPLACE_COGNITO_APP_CLIENT_ID` | `04-security-edge.cognito_user_pool_id` e `cognito_app_client_id` |
| `REPLACE_PRIVATE_SUBNET_IDS` | `01-network.private_subnet_ids`, com IDs separados por vírgula |
| `REPLACE_INGRESS_FRONTEND_SECURITY_GROUP_ID` | `05-compute-eks.ingress_frontend_security_group_id` |

## Ligar o ALB ao API Gateway

Quando o ALB tiver hostname e targets saudáveis, obtenha o ARN do listener HTTP 80. Execute com a região da stack em `$env:AWS_REGION`.

```powershell
$albDns = kubectl -n ourcar-shop get ingress ourcar-shop-internal -o 'jsonpath={.status.loadBalancer.ingress[0].hostname}'
$albArn = aws elbv2 describe-load-balancers --region $env:AWS_REGION --query "LoadBalancers[?DNSName=='$albDns'].LoadBalancerArn | [0]" --output text
$listenerArn = aws elbv2 describe-listeners --region $env:AWS_REGION --load-balancer-arn $albArn --query 'Listeners[?Port==`80`].ListenerArn | [0]' --output text
$listenerArn
```

Use o ARN do **listener** em `EKS_INGRESS_LISTENER_ARN` nas Variables do GitHub Actions do bootstrap e reaplique 04. Para Terraform local, use `TF_VAR_eks_ingress_listener_arn`. O SG frontal já restringe TCP 80 ao SG do VPC Link. Para desmontar, desassocie o listener da stack 04, remova o Ingress enquanto o controller estiver ativo e aguarde a remoção do ALB antes de destruir 05.

### Pendências de infraestrutura antes de expor a borda

- Em 04, adicione `POST /api/v1/auth/confirm` e `POST /api/v1/auth/login` às rotas públicas. Adicione `GET /api/v1/buyers/{id}`, `PUT /api/v1/buyers/{id}` e `GET /api/v1/orders/{id}` às rotas com Cognito JWT. Inclua `PUT` no CORS se o frontend for de outra origem.
- Em 02, confirme o bootstrap dos quatro bancos e usuários dedicados. A stack já define o GSI `status-paymentDeadline-index` com projeção `KEYS_ONLY` e TTL em `expiresAt`, usados pelo Orchestrator.
- A documentação anterior de 05 descreve um NLB. Esta fase usa ALB interno com alvos IP, conforme os manifests. O Terraform existente fornece o controller e o SG de entrada.

## Validação local

`kubectl kustomize k8s/base` renderiza a base e valida a sintaxe YAML. Valide o resultado com `kubeconform -strict` ou, com acesso ao EKS, `kubectl apply --dry-run=client -f k8s/rendered/prod.yaml`. O estado do ALB e a integração do API Gateway exigem verificação no ambiente AWS.
