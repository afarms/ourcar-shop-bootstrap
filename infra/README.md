# Infraestrutura Terraform do ourcar-shop

Use Terraform 1.10 ou superior e credenciais AWS com acesso ao ambiente. <br>
Cada provider AWS usa as tags `Project = "ourcar-shop"`, `ManagedBy = "terraform"` e `Environment = var.environment`.

## Preparação do ambiente

Use esta lista na primeira implantação. Se o ambiente já existe, confira os recursos antes de criar outros.

| Quando | O que preparar fora dos workflows |
| --- | --- |
| Antes do primeiro provisionamento | Crie ou reutilize o [bucket de state](#bucket-de-state). Configure o provedor IAM OIDC `token.actions.githubusercontent.com` com audiência `sts.amazonaws.com`, a role do Bootstrap, o ambiente GitHub `prod` e as [variáveis do repositório](#github-actions). |
| Após [02-databases](02-databases/) | Execute uma vez o [script de criação dos bancos e usuários](02-databases/README.md#bootstrap-único-no-dbeaver). O RDS gerencia a senha administrativa. Cadastre as credenciais de aplicação conforme a tabela abaixo. |
| Antes do plano de [05-compute-eks](05-compute-eks/) | Garanta que o segredo SMTP já exista. A role do Terraform precisa de `secretsmanager:DescribeSecret` para consultar os metadados. |
| Antes do primeiro CD Kubernetes | Confira os segredos de banco e webhook, as cinco imagens no ECR e o acesso da role ao EKS. Se a role ainda não tiver acesso, configure uma EKS Access Entry e as permissões para gerenciar o namespace e os recursos da base. |

### Segredos de aplicação

Crie ou reutilize estes objetos JSON no AWS Secrets Manager da região das stacks. Mantenha os valores fora do Git e dos arquivos Terraform.

| Segredo | Chaves do JSON | Uso |
| --- | --- | --- |
| `ourcar-shop/prod/register-db` | `username`, `password`, `dbname`, `AUTH_JWT_PRIVATE_KEY` | Senha do Register e chave privada RSA para assinar JWTs |
| `ourcar-shop/prod/payment-db` | `username`, `password`, `dbname` | Senha do Payment |
| `ourcar-shop/prod/sales-db` | `username`, `password`, `dbname` | Senha do Sales |
| `ourcar-shop/prod/inventory-db` | `username`, `password`, `dbname` | Senha do Inventory |
| `ourcar-shop/prod/payment-webhook` | `PAYMENT_WEBHOOK_SECRET` | Autenticação do webhook, com pelo menos 32 bytes em UTF-8 |
| `ourcar-shop/prod/notification-smtp` | `smtp_host`, `smtp_port`, `smtp_user`, `smtp_password` | Gmail com STARTTLS em `smtp.gmail.com:587`, conta remetente e senha de app |

O CD lê `password` dos quatro bancos e a converte em `DB_PASSWORD`. Também lê `AUTH_JWT_PRIVATE_KEY` e `PAYMENT_WEBHOOK_SECRET`. Os campos `username` e `dbname` devem corresponder ao [cadastro no PostgreSQL](02-databases/README.md#bootstrap-único-no-dbeaver), mas o CD não os importa. Os ConfigMaps definem `DB_USERNAME`.

Register e Lambda leem o segredo SMTP diretamente com suas próprias roles. O Terraform fornece o identificador e limita `secretsmanager:GetSecretValue` ao ARN do segredo. Se houver chave KMS própria, a permissão de descriptografia fica restrita à chave, ao serviço regional e ao contexto do segredo.


## Configuração por ambiente

O arquivo versionado `environments/prod.tfvars` define a região, o ambiente e o modo público do RDS para a avaliação local. Use `-var-file` para passar esse arquivo às stacks [01-network](01-network/) e [02-databases](02-databases/). Mantenha `rds_publicly_accessible` nessa fonte compartilhada, pois arquivos passados com `-var-file` prevalecem sobre `TF_VAR_*`.

Os workflows passam `environments/prod.tfvars` e o `prod.tfvars` da stack, quando presente. O bootstrap e as stacks [03-messaging](03-messaging/), [04-security-edge](04-security-edge/) e [05-compute-eks](05-compute-eks/) usam apenas `aws_region` e `environment` do arquivo compartilhado. Nesses módulos, passar o arquivo inteiro gera um aviso sobre `rds_publicly_accessible` sem declaração. O aviso não impede a execução.

## Bucket de state

O backend exige um bucket S3 com versionamento, criptografia padrão e bloqueio de acesso público. O nome é definido uma única vez em `environments/state.tfvars.json`, no campo `state_bucket`. Se o bucket já existe, siga para a inicialização das stacks. Use o [bootstrap](../main.tf) a partir da raiz do repositório apenas para criar um bucket novo.

```powershell
terraform init
terraform apply "-var-file=environments/prod.tfvars" "-var-file=environments/state.tfvars.json"
terraform output -raw bucket_name
```

Guarde o state local do bootstrap em armazenamento seguro e preserve o bucket entre testes.

## Inicialização das stacks

Execute o script a partir da raiz do repositório, com o nome da stack e a região real do bucket. Ele lê `state_bucket` de `environments/state.tfvars.json` e passa os valores ao `terraform init` sem gerar cópias locais da configuração. Cada stack usa a chave `<stack>/terraform.tfstate`.

```powershell
.\infra\Initialize-Backend.ps1 -Stack 01-network -Region us-east-1
terraform -chdir=infra/01-network plan "-var-file=../../environments/prod.tfvars" "-var-file=prod.tfvars"
```

O backend usa locking nativo do S3 com `use_lockfile = true`. A identidade do Terraform precisa listar o prefixo, ler e gravar o state e ler, gravar e excluir o objeto `.tflock`. As stacks `02-databases`, `04-security-edge` e `05-compute-eks` também recebem `environments/state.tfvars.json` com `-var-file` no plano para consultar os states de origem. Se trocar de bucket após gravar state, use o procedimento de migração do Terraform antes de continuar.

## Rede e RDS

A stack [01-network](01-network/) distribui as sub-redes em duas zonas de disponibilidade. As duas sub-redes privadas compartilham um NAT Gateway na primeira zona. O grupo de segurança dos nós do EKS permite o acesso ao PostgreSQL.

O arquivo `environments/prod.tfvars` define `rds_publicly_accessible` para a rede e o RDS. Para acessar o RDS pelo DBeaver via internet, configure o segredo `DB_ADMIN_ALLOWED_CIDRS` em **Settings → Secrets and variables → Actions → Secrets** no repositório do Bootstrap.

Informe uma lista JSON com os endereços IPv4 públicos autorizados, cada um com o sufixo `/32`. Por exemplo, em `["203.0.113.10/32"]`, substitua `203.0.113.10` pelo IPv4 público da sua conexão. Reaplique [01-network](01-network/) para liberar o acesso.

Ao terminar, remova da lista apenas os endereços que perderam a autorização e reaplique a stack. Use `[]` para revogar todo o acesso administrativo externo.

## Mensageria

A stack [03-messaging](03-messaging/) cria [cinco filas SQS Standard](03-messaging/locals.tf), cada uma com uma DLQ exclusiva. As filas exigem HTTPS e usam criptografia SSE-KMS. A stack [05-compute-eks](05-compute-eks/) configura as permissões de SQS e KMS das aplicações e da Lambda.

| Configuração padrão | Valor |
| --- | --- |
| Retenção | 4 dias na fila principal e 14 dias na DLQ |
| Recebimentos antes da DLQ | 5 por mensagem |
| Espera por mensagens (long polling) | 20 segundos nas filas principais |
| Visibilidade | 60 segundos nas demais filas e 270 segundos em `notification-command-queue` |

Ao alterar o timeout da Lambda, mantenha `notification_lambda_timeout_seconds` alinhado à função. A fila de notificações usa o maior valor entre a visibilidade geral e seis vezes esse timeout. Para reprocessar mensagens, corrija a causa da falha e preserve o identificador original para deduplicação. Os [outputs](03-messaging/outputs.tf) das DLQs usam o nome da fila principal como chave.

## API Gateway e autenticação

A stack [04-security-edge](04-security-edge/) cria a HTTP API com acesso público via HTTPS. Sem o ARN do listener, a API ainda não tem rotas de aplicação. Após a [ativação da borda](#ordem-de-implantação-e-desmontagem), o VPC Link encaminha o caminho original ao ALB interno por HTTP na porta 80.

| [Rotas do API Gateway](04-security-edge/apigateway.tf) | Validação na borda |
| --- | --- |
| Cadastro, login, recuperação de senha, descoberta OpenID, JWKS, webhook de pagamento e documentação | Sem exigência de JWT pelo Gateway |
| Consulta e edição do comprador, veículos e pedidos | JWT no cabeçalho `Authorization`, com emissor `<http_api_endpoint>/api/v1/auth` e destinatário esperado (`aud`) `ourcar-shop-api` |

Para acesso pelo navegador, configure `cors_allowed_origins` com as origens autorizadas, incluindo esquema e porta quando necessário. O CloudWatch mantém os logs de acesso do estágio `$default` por sete dias.


## GitHub Actions

Configure os valores abaixo em **Settings → Secrets and variables → Actions** do repositório `ourcar-shop-bootstrap`. Os workflows usam Terraform 1.14.7 e credenciais temporárias via OIDC.

| Nome | Tipo | Uso |
| --- | --- | --- |
| `AWS_ROLE_ARN` | Variable | ARN da role OIDC do Bootstrap, usada pelo Terraform e pelo CD Kubernetes. Além dos subjects de Terraform, autorize o environment `prod` e conceda as permissões de CD e acesso ao EKS. |
| `AWS_REGION` | Variable | Região do backend S3 e da sessão AWS. Use `us-east-1`, igual a `environments/prod.tfvars`. |
| `TF_STATE_BUCKET` | Variable | Bucket S3 existente. Use o mesmo bucket de `environments/state.tfvars.json`. Obrigatório para dispatch e CD Kubernetes. Habilita a tentativa de plan autenticado em PR elegível. |
| `DB_ADMIN_ALLOWED_CIDRS` | Secret | Opcional em [01-network](01-network/). Lista JSON de IPv4 administrativos em `/32`, como `["203.0.113.10/32"]`. Sem valor, usa `[]`. |
| `EKS_INGRESS_LISTENER_ARN` | Variable | Opcional em [04-security-edge](04-security-edge/). ARN do listener interno. Ausente ou vazio na primeira implantação e na desconexão da borda. |
| `NOTIFICATION_CONSUMER_ENABLED` | Variable | Opcional em [05-compute-eks](05-compute-eks/). Ausente ou vazio mantém o default `false`. Use `true` após publicar o handler funcional e validar o envio SMTP. |

[Terraform PR](../.github/workflows/terraform-pr.yml) verifica formatação e valida as cinco stacks em paralelo com `init -backend=false`. O plan autenticado roda em PRs com branch no próprio repositório, exceto os do Dependabot, quando o bucket está configurado. Trate as branches internas elegíveis como código confiável, pois o plan executa o código do PR com a role AWS configurada. A trust policy OIDC precisa autorizar o contexto de PR, além da ref usada no dispatch, conforme a política da conta. Ausência confirmada de state upstream gera uma anotação e pula o plan da stack dependente. Erros de IAM, S3 ou do próprio plan falham no check.

[Terraform manual](../.github/workflows/terraform-dispatch.yml) aceita `plan`, `apply` e `destroy` por stack. O apply executa o plano salvo na mesma execução, e o destroy exige `confirm_destroy` exatamente igual a `DESTROY-<stack>`, por exemplo `DESTROY-02-databases`. Os dispatches da mesma stack são serializados e o locking do backend S3 permanece ativo. O fluxo assume que o bucket do bootstrap já existe e que a role consegue ler os states upstream e operar os objetos `.tflock`, além das permissões de provisionamento. Execute a primeira implantação em ordem e aguarde o sucesso de cada apply antes de iniciar uma stack dependente.

Para o CD, autorize o subject OIDC `repo:afarms/ourcar-shop-bootstrap:environment:prod`. Restrinja o ambiente à `main`. Além das permissões Terraform, a role precisa ler os cinco states (`s3:GetObject`), consultar imagens (`ecr:DescribeImages`), descrever o cluster (`eks:DescribeCluster`) e consultar o ALB e seus listeners (`elasticloadbalancing:DescribeLoadBalancers` e `elasticloadbalancing:DescribeListeners`).

Conceda ao CD `secretsmanager:GetSecretValue` nos quatro segredos de banco e no de webhook. Quando aplicável, limite `kms:Decrypt` às chaves que protegem esses segredos e os states.

## Ordem de implantação e desmontagem

As stacks disponíveis são [`01-network`](01-network/), [`02-databases`](02-databases/README.md), [`03-messaging`](03-messaging/), [`04-security-edge`](04-security-edge/) e [`05-compute-eks`](05-compute-eks/README.md).

| Operação | Ordem |
| --- | --- |
| `apply` | `01-network` → `02-databases` → `03-messaging` → `04-security-edge` com listener vazio → `05-compute-eks` |
| `destroy` | `apply` de `04-security-edge` com listener vazio → `destroy` de `05-compute-eks` → `04-security-edge` → `03-messaging` → `02-databases` → `01-network` |

1. Siga a [preparação do ambiente](#preparação-do-ambiente) nos intervalos entre as stacks. Após provisionar o ECR e a Lambda, publique as cinco imagens e o ZIP da função. O [Terraform do ECR](05-compute-eks/ecr.tf) já permite atualizar `latest` e mantém as demais tags imutáveis.
2. Execute o [CD Kubernetes](../k8s/README.md#publicar-pelo-github-actions). Copie o ARN do listener do resumo da execução para a variável `EKS_INGRESS_LISTENER_ARN` e reaplique [04-security-edge](04-security-edge/) para conectar o API Gateway ao ALB.
3. Após validar o envio SMTP, defina `NOTIFICATION_CONSUMER_ENABLED=true` e reaplique [05-compute-eks](05-compute-eks/) para ativar o consumo da fila.

Para desmontar, limpe `EKS_INGRESS_LISTENER_ARN` e reaplique [04-security-edge](04-security-edge/) para remover a integração. Antes de destruir [05-compute-eks](05-compute-eks/), remova o Ingress `ourcar-shop-internal` enquanto o controller estiver ativo, aguarde a remoção do ALB e trate as imagens dos repositórios ECR conforme o guia de compute. Confirme a retenção dos dados antes de destruir [02-databases](02-databases/). O NAT Gateway e o RDS continuam gerando cobrança enquanto estiverem provisionados. [Guia de compute](05-compute-eks/README.md)
