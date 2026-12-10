# Infraestrutura Terraform do ourcar-shop

Use Terraform 1.10 ou superior e credenciais AWS com acesso ao ambiente. Cada provider AWS usa as tags `Project = "ourcar-shop"`, `ManagedBy = "terraform"` e `Environment = var.environment`.

## Configuração por ambiente

O arquivo versionado `environments/prod.tfvars` define a região, o ambiente e o modo público do RDS para a avaliação acadêmica. Passe esse arquivo com `-var-file` em 01 e 02. Mantenha `rds_publicly_accessible` nessa fonte compartilhada, pois arquivos passados com `-var-file` prevalecem sobre `TF_VAR_*`.

O bootstrap e as stacks 03–05 consomem somente `aws_region` e `environment` entre esses valores. Se receberem o arquivo inteiro, o Terraform emite um aviso sobre `rds_publicly_accessible` sem declaração. Para evitar o aviso na automação, forneça somente as duas entradas comuns a esses módulos, derivadas da mesma configuração de ambiente. Use o `prod.tfvars` de cada stack para entradas específicas versionadas.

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

## Ordem de implantação e desmontagem

As stacks disponíveis são `01-network`, [`02-databases`](02-databases/README.md), [`03-messaging`](03-messaging/README.md), [`04-security-edge`](04-security-edge/README.md) e [`05-compute-eks`](05-compute-eks/README.md).

| Operação | Ordem |
| --- | --- |
| `apply` | `01-network` → `02-databases` → `03-messaging` → `04-security-edge` → `05-compute-eks` |
| `destroy` | `05-compute-eks` → `04-security-edge` → `03-messaging` → `02-databases` → `01-network` |

Associe a integração privada do API Gateway após a criação do ingress e desassocie-a antes de destruir o compute. Entre testes, desligue o compute quando precisar preservar bancos e filas. O NAT Gateway e o RDS continuam gerando cobrança enquanto estiverem provisionados.
