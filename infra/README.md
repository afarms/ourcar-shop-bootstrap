# Infraestrutura Terraform do ourcar-shop

Use Terraform 1.10 ou superior e credenciais AWS com acesso ao ambiente. Cada provider AWS usa as tags `Project = "ourcar-shop"`, `ManagedBy = "terraform"` e `Environment = var.environment`.

## Configuração por ambiente

O arquivo versionado `environments/prod.tfvars` define a região, o ambiente e o modo público do RDS para a avaliação acadêmica. Passe esse arquivo com `-var-file` em 01 e 02. Mantenha `rds_publicly_accessible` nessa fonte compartilhada, pois arquivos passados com `-var-file` prevalecem sobre `TF_VAR_*`.

Os workflows passam `environments/prod.tfvars` e o `prod.tfvars` da stack, quando presente. O bootstrap e as stacks 03–05 usam apenas `aws_region` e `environment` do arquivo compartilhado. Nesses módulos, passar o arquivo inteiro gera um aviso sobre `rds_publicly_accessible` sem declaração. O aviso não impede a execução.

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

As futuras stacks podem consultar os outputs por `terraform_remote_state` usando o bucket, a região e a chave da stack de origem. Conceda acesso ao state apenas às identidades que precisam dele.

## Rede e RDS

Informe duas AZs da região. O único NAT Gateway fica na primeira AZ e atende às duas subnets privadas. Para o VPC Link, configure o listener do ingress privado em TCP 80 ou 443. Associe o Security Group de EKS aos nodes ou workloads que precisam acessar o PostgreSQL.

O modo público do RDS em prod vem de `environments/prod.tfvars` para a rede e a stack de bancos. Para acesso pelo DBeaver, forneça `db_admin_allowed_cidrs` à rede com os IPv4 administrativos autorizados em `/32`. A lista vazia mantém a entrada administrativa fechada.

Em `05-compute-eks`, passe o `prod.tfvars` da stack para manter os endpoints público e privado ativos. Com `eks_public_access_cidrs` vazio, o endpoint público aceita origens IPv4 de toda a internet para atender aos IPs variáveis dos runners hospedados pelo GitHub. O Helm se autentica via IAM, e o principal precisa de autorização no cluster via EKS Access Entry. O criador do cluster recebe acesso inicial. Para um cluster existente criado por outra identidade, verifique o acesso da role do workflow antes de operar o Helm.

## GitHub Actions

Configure os valores abaixo em **Settings → Secrets and variables → Actions** do repositório `ourcar-shop-bootstrap`. Os workflows usam Terraform 1.14.7 e credenciais temporárias via OIDC.

| Nome | Tipo | Uso |
| --- | --- | --- |
| `AWS_ROLE_ARN` | Variable | ARN da role OIDC do Bootstrap, usada pelo Terraform e pelo CD Kubernetes. Além dos subjects de Terraform, autorize o environment `prod` e conceda as permissões de CD e acesso ao EKS. |
| `AWS_REGION` | Variable | Região do backend S3 e da sessão AWS. Use `us-east-1`, igual a `environments/prod.tfvars`. |
| `TF_STATE_BUCKET` | Variable | Bucket S3 existente. Use o mesmo bucket de `environments/state.tfvars.json`. Obrigatório para dispatch e CD Kubernetes. Habilita a tentativa de plan autenticado em PR elegível. |
| `DB_ADMIN_ALLOWED_CIDRS` | Secret | Opcional em 01. Lista JSON de IPv4 administrativos em `/32`, como `["203.0.113.10/32"]`. Sem valor, usa `[]`. |
| `EKS_INGRESS_LISTENER_ARN` | Variable | Opcional em 04. ARN do listener interno. Ausente ou vazio na primeira implantação e na desconexão da borda. |
| `NOTIFICATION_CONSUMER_ENABLED` | Variable | Opcional em 05. Ausente ou vazio mantém o default `false`. Use `true` após publicar o handler funcional e validar o envio SMTP. |

[Terraform PR](../.github/workflows/terraform-pr.yml) verifica formatação e valida as cinco stacks em paralelo com `init -backend=false`. O plan autenticado roda em PRs com branch no próprio repositório, exceto os do Dependabot, quando o bucket está configurado. Trate as branches internas elegíveis como código confiável, pois o plan executa o código do PR com a role AWS configurada. A trust policy OIDC precisa autorizar o contexto de PR, além da ref usada no dispatch, conforme a política da conta. Ausência confirmada de state upstream gera uma anotação e pula o plan da stack dependente. Erros de IAM, S3 ou do próprio plan falham no check.

[Terraform manual](../.github/workflows/terraform-dispatch.yml) aceita `plan`, `apply` e `destroy` por stack. O apply executa o plano salvo na mesma execução, e o destroy exige `confirm_destroy` exatamente igual a `DESTROY-<stack>`, por exemplo `DESTROY-02-databases`. Os dispatches da mesma stack são serializados e o locking do backend S3 permanece ativo. O fluxo assume que o bucket do bootstrap já existe e que a role consegue ler os states upstream e operar os objetos `.tflock`, além das permissões de provisionamento. Execute a primeira implantação em ordem e aguarde o sucesso de cada apply antes de iniciar uma stack dependente.

## E-mail transacional

Register e Lambda usam Gmail SMTP com STARTTLS obrigatório em `smtp.gmail.com:587`, com credenciais do AWS Secrets Manager em `ourcar-shop/prod/notification-smtp`. A stack 05 consulta os metadados do segredo existente e fornece `smtp_secret_id` ao CD. O valor não passa pelo state nem pelo ConfigMap. A role da Lambda e a IRSA do Register permitem `secretsmanager:GetSecretValue` somente no ARN desse segredo. Se houver chave KMS própria, `kms:Decrypt` fica limitado à chave, ao serviço regional e ao contexto do segredo.

## Ordem de implantação e desmontagem

As stacks disponíveis são `01-network`, [`02-databases`](02-databases/README.md), [`03-messaging`](03-messaging/README.md), [`04-security-edge`](04-security-edge/README.md) e [`05-compute-eks`](05-compute-eks/README.md).

| Operação | Ordem |
| --- | --- |
| `apply` | `01-network` → `02-databases` → `03-messaging` → `04-security-edge` com listener vazio → `05-compute-eks` |
| `destroy` | `apply` de `04-security-edge` com listener vazio → `destroy` de `05-compute-eks` → `04-security-edge` → `03-messaging` → `02-databases` → `01-network` |

O CD Kubernetes lê os outputs nos cinco objetos `<stack>/terraform.tfstate` do bucket. Os inputs da borda continuam sendo configurados nos workflows Terraform. Depois de provisionar as stacks, publique as imagens e a Lambda e aplique os manifests pelo CD de Kubernetes. Configure o ARN do listener HTTP do ALB interno em `EKS_INGRESS_LISTENER_ARN` e reaplique 04 para publicar as rotas, incluindo cadastro e login públicos e as consultas e edição autenticadas. O CORS inclui `PUT` quando há origens configuradas. Depois de validar o envio SMTP, habilite `NOTIFICATION_CONSUMER_ENABLED=true` e reaplique 05. Revise nesse plano a exceção de mutabilidade de `latest` nos cinco ECRs. [Configuração OIDC, Variables e ordem do primeiro deploy](../k8s/README.md#publicar-pelo-github-actions)

Para desmontar, limpe `EKS_INGRESS_LISTENER_ARN` e reaplique 04 para remover a integração. Antes de destruir 05, remova o Ingress `ourcar-shop-internal` enquanto o controller estiver ativo, aguarde a remoção do ALB e trate as imagens dos repositórios ECR conforme o guia de compute. Confirme a retenção dos dados antes de destruir 02. O NAT Gateway e o RDS continuam gerando cobrança enquanto estiverem provisionados. [Guia de compute](05-compute-eks/README.md)
