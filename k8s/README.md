# Manifests Kubernetes do ourcar-shop

A base Kustomize cria o namespace `ourcar-shop`, as ServiceAccounts IRSA, os ConfigMaps, os Deployments, os Services ClusterIP, os HPAs e o Ingress interno. Os manifests aguardam as imagens, os valores da infraestrutura e os Secrets do ambiente.

| Serviço | Porta | ServiceAccount | Chave nos outputs de IRSA/ECR |
| --- | ---: | --- | --- |
| Register | 8081 | `register-service` | `register-service` |
| Inventory | 8080 | `ourcar-shop-inventory-service` | `inventory-service` |
| Sales | 8082 | `sales-service` | `sales-service` |
| Orchestrator | 8083 | `orchestrator` | `orchestrator` |
| Payment | 8084 | `payment-service` | `payment-service` |

Todos os Deployments usam o usuário 10001, requests de 150m e 384 MiB, limites de 750m e 768 MiB e heap máximo de 60% do limite. O HPA começa com uma réplica, pode chegar a três e considera 70% do request de CPU e 512 MiB de memória média por pod. Esses valores são um ponto de partida para os nós `t3.medium`. CPU e memória disponíveis, conexões RDS e latência devem ser medidas no teste de carga, especialmente se vários serviços atingirem o máximo ao mesmo tempo. A liveness usa `/actuator/health/liveness`, a readiness usa `/actuator/health/readiness` e o startup permite cerca de 180 segundos. A readiness dos quatro serviços relacionais inclui o banco.

## Publicar pelo GitHub Actions

Crie o environment `prod` nos sete repositórios e restrinja os deploys à branch `main`. Os workflows usam AWS OIDC, com `id-token: write` e `contents: read`. Configure as Variables abaixo no repositório ou no environment `prod`.

| Repositórios | GitHub Variables do CD | GitHub Secrets do CD |
| --- | --- | --- |
| `ourcar-shop-register-service`, `ourcar-shop-inventory-service`, `ourcar-shop-sales-service`, `ourcar-shop-orchestrator`, `ourcar-shop-payment-service` | `AWS_REGION`, `AWS_ROLE_ARN` | Nenhum |
| `ourcar-shop-notification-lambda` | `AWS_REGION`, `AWS_ROLE_ARN` | Nenhum |
| `ourcar-shop-bootstrap` | `AWS_REGION`, `AWS_ROLE_ARN`, `TF_STATE_BUCKET` | Nenhum |

`AWS_REGION` é a região das stacks. `AWS_ROLE_ARN` identifica a role assumida pelo repositório via OIDC. Os ARNs podem variar por repositório. No Bootstrap, mantenha as três Variables no escopo do repositório para que os workflows Terraform também possam acessá-las. As entradas exclusivas do Terraform, como `SES_SENDER_EMAIL`, `EKS_INGRESS_LISTENER_ARN` e `NOTIFICATION_CONSUMER_ENABLED`, estão no [guia de infraestrutura](../infra/README.md#ordem-de-implantação-e-desmontagem).

O `k8s-cd.yml` lê `<stack>/terraform.tfstate` para as cinco stacks de 01 a 05 no bucket `TF_STATE_BUCKET`. O estado é processado em memória. Os outputs preenchem a base em uma pasta temporária e as tags das imagens são resolvidas para digests no ECR. Remova as Variables manuais de infraestrutura e `K8S_SECRETS_ARN` após publicar o workflow atualizado.

### Segredos da aplicação

| Nome no AWS Secrets Manager | Chave no JSON |
| --- | --- |
| `ourcar-shop/prod/register-db` | `password`, `AUTH_JWT_PRIVATE_KEY` |
| `ourcar-shop/prod/inventory-db` | `password` |
| `ourcar-shop/prod/sales-db` | `password` |
| `ourcar-shop/prod/payment-db` | `password` |
| `ourcar-shop/prod/payment-webhook` | `PAYMENT_WEBHOOK_SECRET` |

Reaproveite os segredos dos usuários já criados no PostgreSQL e cadastre o segredo do webhook com pelo menos 32 bytes em UTF-8. O Bootstrap mascara os valores, sincroniza quatro Kubernetes Secrets por server-side apply e injeta o segredo do webhook apenas no Payment. O segredo mestre gerenciado pelo RDS fica fora desse fluxo. Após uma rotação, reinicie os Deployments afetados para recarregar as variáveis de ambiente.

### Trust e permissões de CD

Crie ou reutilize o provedor IAM OIDC `token.actions.githubusercontent.com` com a audiência `sts.amazonaws.com`. Use `sts:AssumeRoleWithWebIdentity` e restrinja `aud` e `sub` por igualdade. Exemplo para Inventory no GitHub de `afarms`, com o ID da conta AWS a preencher.

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {
      "Federated": "arn:aws:iam::<account-id>:oidc-provider/token.actions.githubusercontent.com"
    },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {
        "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
        "token.actions.githubusercontent.com:sub": "repo:afarms/ourcar-shop-inventory-service:environment:prod"
      }
    }
  }]
}
```

Use o mesmo formato de subject em `ourcar-shop-register-service`, `ourcar-shop-inventory-service`, `ourcar-shop-sales-service`, `ourcar-shop-orchestrator`, `ourcar-shop-payment-service`, `ourcar-shop-notification-lambda` e `ourcar-shop-bootstrap`, com o proprietário do respectivo repositório. O subject de um environment usa o nome do environment. A proteção da branch `main` deve ser configurada no GitHub. Atribua permissões por repositório. No Bootstrap, a role usada pelo Terraform também precisa confiar no subject de CD `repo:<owner>/ourcar-shop-bootstrap:environment:prod` e ter as permissões adicionais abaixo e acesso ao EKS. Preserve os subjects necessários aos workflows Terraform.

| Role de CD | Permissões IAM | Escopo |
| --- | --- | --- |
| Java | `ecr:GetAuthorizationToken` | `*` |
| Java | `ecr:DescribeRepositories`, `ecr:DescribeImages`, `ecr:BatchGetImage`, `ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage` | ECR do respectivo serviço |
| Java e Bootstrap | `eks:DescribeCluster` | ARN do EKS |
| Lambda | `lambda:UpdateFunctionCode`, `lambda:GetFunctionConfiguration` | ARN de `ourcar-shop-notification-lambda` |
| Bootstrap | `ecr:DescribeImages` | Cinco ECRs Java |
| Bootstrap | `s3:GetObject` | Os cinco objetos `<stack>/terraform.tfstate` no bucket indicado por `TF_STATE_BUCKET` |
| Bootstrap | `secretsmanager:GetSecretValue` | ARNs dos cinco segredos da tabela acima |
| Bootstrap | `kms:Decrypt` quando houver chave KMS gerenciada pelo cliente | Chaves que protegem os states ou os cinco segredos |
| Bootstrap | `elasticloadbalancing:DescribeLoadBalancers`, `elasticloadbalancing:DescribeListeners` | `*` |

O cluster usa o modo de autenticação `API`. Um administrador deve criar uma EKS Access Entry do tipo `STANDARD` para cada role de CD Java e Bootstrap, associá-la a grupos Kubernetes e vincular os grupos a RBAC. Cada Java precisa de `get`, `patch`, `list` e `watch` em Deployments de `ourcar-shop` para consultar, atualizar e aguardar o rollout. O Bootstrap precisa de `get` e `patch` no namespace `ourcar-shop` no escopo do cluster. No namespace, conceda `get` e `patch` para ServiceAccounts, ConfigMaps, Secrets, Deployments, Services, HPAs e Ingresses, além de `list` e `watch` em Deployments. O apply server-side usa `PATCH`; conceda também `create` para provisionamento inicial. Um administrador pode pré-criar o namespace e o RoleBinding de Bootstrap para limitar a autorização com escopo de cluster. Se o endpoint Kubernetes for privado ou usar CIDRs restritos, execute os jobs de rollout em um runner com conectividade para ele.

### Atualizar a chave do Inventory

Para um ambiente que já criou o ECR `ourcar-shop-inventory-service`, execute o plan da stack 05 e confirme que o ECR, a política de lifecycle, a role IRSA e a política de mensageria são movidos para a chave `inventory-service` no state. Os blocos `moved` fazem essa migração no apply. A role conserva seu ARN físico, e a trust policy aponta para a ServiceAccount `ourcar-shop-inventory-service`. Se o ECR legado `vehicle-inventory-service` já foi excluído, o refresh remove a referência e a configuração atual deixa de gerenciá-lo.

Após aplicar, confirme que a chave `inventory-service` está nos outputs `ecr_repository_urls` e `irsa_role_arns`. O CD lê os dois mapas do state da stack 05. Confira a exceção de `latest` no ECR antes de publicar imagens.

### Preparar as tags do ECR

A stack 05 provisiona ECR com todas as tags imutáveis. Antes do primeiro CD Java, um operador com `ecr:PutImageTagMutability` deve habilitar uma exceção exata para `latest` em cada um dos cinco repositórios. As tags por commit continuam imutáveis e o CD valida a política antes de publicar.

```bash
for service in register-service inventory-service sales-service orchestrator payment-service; do
  aws ecr put-image-tag-mutability --repository-name "ourcar-shop-$service" \
    --image-tag-mutability IMMUTABLE_WITH_EXCLUSION \
    --image-tag-mutability-exclusion-filters filterType=WILDCARD,filter=latest
done
```

Essa configuração operacional ficará como drift até ser declarada na stack 05. Revise o plano e restaure a exceção se um `apply` de 05 voltar para `IMMUTABLE`, inclusive ao habilitar o consumidor da Lambda. A role de CD precisa somente consultar essa configuração.

### Primeiro deploy com autenticação do Register

1. Faça o apply da stack 04 para criar a HTTP API e da stack 05 para criar o EKS e as permissões do SES. Em instalação nova, deixe `EKS_INGRESS_LISTENER_ARN` vazio na primeira execução. A remoção do Cognito em um state antigo aparecerá como exclusão no plan. Confira a conta e o state antes de aplicar.
2. Prepare a chave RSA pelo `make jwt-key` do Register e grave o valor no campo `AUTH_JWT_PRIVATE_KEY` do segredo `ourcar-shop/prod/register-db`. Preserve a chave `password` do RDS. Confirme a identidade remetente no SES. No sandbox, os destinatários do teste também precisam estar verificados.
3. Publique as imagens do Register, Inventory e Sales e execute o CD do Bootstrap. O CD monta a chave privada somente no Register e os outros serviços consultam sua chave pública pelo Service interno.
4. Após criar o Ingress, associe seu listener à stack 04 e reaplique. Teste o JWKS público em `/api/v1/auth/.well-known/jwks.json` antes de testar as rotas protegidas. Crie o primeiro admin conforme o [README do Register](../../ourcar-shop-register-service/README.md#primeiro-administrador-em-um-banco-novo).

### Publicação completa

1. Provisione as stacks 01 a 05 e os bancos e usuários dedicados. Aplique a atualização da stack 04 com `EKS_INGRESS_LISTENER_ARN` vazio se o ALB ainda não existir. Prepare o ECR, as roles OIDC, as Access Entries e os cinco segredos de aplicação.
2. Publique as imagens dos cinco serviços Java pelo CD. Para executar manualmente só build/push, selecione `deploy_to_eks=false`. Em ambiente com a identidade legada de Inventory, faça o rollout do Orchestrator compatível com as duas origens antes de atualizar o Inventory para `ourcar-shop-inventory-service`. Rode também o CD da Notification Lambda para publicar o ZIP sobre o stub.
3. No Bootstrap, rode `k8s-cd.yml` na `main`. Os cinco inputs `*_image_tag` aceitam `latest` ou uma tag de commit. Use `dry_run=true` para consultar o S3 e ECR, validar com kubeconform e executar `kubectl apply --dry-run=server`. Se o namespace ainda não existir, o job usa `--dry-run=client`. O dry run dispensa a leitura dos cinco segredos. Rode com `dry_run=false` (padrão) para aplicar o bundle CA, os Secrets e a base e aguardar os rollouts. Execute em uma janela sem rollouts Java simultâneos.
4. Copie o ARN informado pelo job para a Variable `EKS_INGRESS_LISTENER_ARN` do Bootstrap e reaplique a stack 04. Se o listener estiver sendo provisionado, use os comandos de consulta abaixo.
5. Confirme a identidade de remetente no SES e a capacidade de enviar aos destinatários previstos. Configure `NOTIFICATION_CONSUMER_ENABLED=true` e reaplique 05 para ativar o mapeamento SQS. Revise a política de tags ECR após esse apply.

## Conexões PostgreSQL por pod

Register, Inventory, Sales e Payment usam pools Hikari com no máximo quatro conexões e mínimo de uma conexão ociosa por pod. Os limites ficam no template dos Deployments para que a mudança seja aplicada por rollout. Com três réplicas por serviço, o teto dos quatro pools é 48. Com uma réplica adicional por serviço durante rollouts simultâneos, a estimativa sobe para 64, antes de conexões administrativas e pods antigos ainda em encerramento. Confira `max_connections` e `pg_stat_activity` no RDS antes de elevar esses limites.

Se o RDS já estiver sem slots, priorize recuperar margem e aguarde cada rollout antes de iniciar outro. Confira os eventos do pod e o log anterior para distinguir saturação do banco de falhas na imagem ou nas probes.

## Swagger dos serviços HTTP

Use a **Invoke URL** do API Gateway como base e acrescente o caminho do serviço.

| Serviço | Swagger local | Swagger pelo API Gateway |
| --- | --- | --- |
| Register | `http://localhost:8081/swagger-ui.html` | `/docs/register/swagger-ui.html` |
| Inventory | `http://localhost:8080/swagger-ui.html` | `/docs/inventory/swagger-ui.html` |
| Sales | `http://localhost:8082/swagger-ui.html` | `/docs/sales/swagger-ui.html` |
| Payment | `http://localhost:8084/swagger-ui.html` | `/docs/payment/swagger-ui.html` |

Nos serviços autenticados, cole o JWT em **Authorize** para executar as operações protegidas em **Try it out**. O Payment usa os cabeçalhos `X-Webhook-Timestamp` e `X-Webhook-Signature` no webhook. Calcule a assinatura sobre os bytes exatos do JSON que será enviado.

Para publicar esses caminhos, publique as novas imagens dos quatro serviços, reaplique o Ingress pelo CD Kubernetes selecionando as versões desejadas e aplique a stack `04-security-edge` com `EKS_INGRESS_LISTENER_ARN` preenchido. O Swagger e os JSONs OpenAPI ficam acessíveis por GET, e as rotas de negócio mantêm as políticas de autenticação existentes.

## Renderizar e aplicar manualmente

1. Provisione as stacks 01 a 05. Na inicialização da stack 04, deixe `EKS_INGRESS_LISTENER_ARN` vazio. Confirme que seu contexto aponta para o EKS correto e que a classe `alb`, AWS Load Balancer Controller e Metrics Server estão disponíveis.
2. A partir de `ourcar-shop-bootstrap`, renderize a base com `kubectl kustomize k8s/base`. Gere uma cópia em `k8s/rendered/`, que é ignorada pelo Git, e preencha os placeholders nela. Use a tabela abaixo e informe tags imutáveis ou digests.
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
| `REPLACE_AUTH_ISSUER` | `04-security-edge.http_api_endpoint` seguido de `/api/v1/auth` |
| `REPLACE_AUTH_SES_SENDER_EMAIL` | `05-compute-eks.ses_sender_email` |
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

- A stack 04 inclui `POST /api/v1/auth/login` e as rotas públicas de recuperação de senha e `GET /api/v1/buyers/{id}`, `PUT /api/v1/buyers/{id}` e `GET /api/v1/orders/{id}` com JWT do Register. O CORS inclui `PUT` quando há origens configuradas. Aplique 04 com o listener configurado para publicar as rotas.

### Datadog Operator e Agent

O cluster `ourcar-shop-prod`, em `us-east-1`, usa o Datadog Operator instalado via Helm e o recurso `DatadogAgent/datadog` no namespace `datadog`. Para reproduzir a instalação, confirme o contexto com `kubectl config current-context` e execute os comandos a seguir a partir da raiz do Bootstrap.

```bash
helm repo add datadog https://helm.datadoghq.com
helm repo update
helm upgrade --install datadog-operator datadog/datadog-operator \
  --namespace datadog --create-namespace
```

Antes de aplicar o Agent, disponibilize o Secret `datadog-secret` com a chave `api-key` no namespace `datadog`. Em uma instalação nova, use um terminal privado no Bash:

```bash
read -rs -p 'Datadog API key: ' DD_API_KEY
printf '\n'
kubectl -n datadog create secret generic datadog-secret \
  --from-literal="api-key=${DD_API_KEY:?Informe a API key}"
unset DD_API_KEY
```

Após a instalação do Operator e do CRD, aplique e confira o recurso:

```bash
kubectl wait --for=condition=Established crd/datadogagents.datadoghq.com --timeout=120s
kubectl apply -f k8s/monitoring/datadog-agent.yaml
kubectl -n datadog get datadogagent datadog
kubectl -n datadog get deployments,daemonsets,pods
```

O manifesto [datadog-agent.yaml](monitoring/datadog-agent.yaml) referencia o Secret, configura o site US1 (`datadoghq.com`) e habilita Cluster Checks e Kubernetes Explorer. Ele é aplicado separadamente de `k8s/base`, que continua validada com kubeconform estrito. Os cinco Deployments e seus templates de Pod têm Unified Service Tagging com `env:prod` e o nome de cada serviço em `service`. Os labels entram no cluster pelo CD de manifests. [Instalação do Datadog Operator](https://docs.datadoghq.com/containers/kubernetes/installation/?tab=datadogoperator)

### Publicar o cadastro sem confirmação de e-mail

1. Publique o Sales primeiro. A criação de pedidos passa a aceitar o JWT de comprador com o e-mail cadastrado, inclusive tokens emitidos pela versão anterior do Register.
2. Publique o Register em uma janela de manutenção. A migração Liquibase `000004` remove a coluna consultada pela versão anterior durante o login. Evite encaminhar tráfego às réplicas antigas durante essa migração. Contas, credenciais e códigos de recuperação existentes são preservados.
3. Aplique a stack `04-security-edge` e publique o ingress pelo CD do Bootstrap para remover as duas rotas de confirmação do cadastro.
- Em 02, confirme o bootstrap dos quatro bancos e usuários dedicados. A stack já define o GSI `status-paymentDeadline-index` com projeção `KEYS_ONLY` e TTL em `expiresAt`, usados pelo Orchestrator.
- A documentação anterior de 05 descreve um NLB. Esta fase usa ALB interno com alvos IP, conforme os manifests. O Terraform existente fornece o controller e o SG de entrada.

## Validação local

`kubectl kustomize k8s/base` renderiza a base e valida a sintaxe YAML. Valide o resultado com `kubeconform -strict` ou, com acesso ao EKS, `kubectl apply --dry-run=client -f k8s/rendered/prod.yaml`. O estado do ALB e a integração do API Gateway exigem verificação no ambiente AWS.
