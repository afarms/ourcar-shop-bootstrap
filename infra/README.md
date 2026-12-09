# Infraestrutura Terraform do ourcar-shop

Use Terraform 1.10 ou superior e credenciais AWS com acesso ao ambiente. Cada provider AWS usa as tags `Project = "ourcar-shop"`, `ManagedBy = "terraform"` e `Environment = var.environment`.

## Configuração por ambiente

Copie `environments/prod.tfvars.example` para `environments/prod.tfvars` e ajuste a região e o ambiente. Passe esse arquivo com `-var-file` no bootstrap e nas stacks. Cada módulo raiz declara suas entradas e recebe os valores do mesmo arquivo. Se você já tem um `terraform.tfvars` local, mova `aws_region` e `environment` para o arquivo do ambiente para evitar valores concorrentes.

Use o `terraform.tfvars` de cada módulo para entradas específicas, como nome do bucket, nome do cluster e zonas. Os defaults ficam junto à declaração de cada variável. Use `locals` para expressões reutilizadas dentro do módulo, como o prefixo dos nomes e o modo efetivo do RDS na rede.

```powershell
Copy-Item environments/prod.tfvars.example environments/prod.tfvars
```

## Bucket de state

O backend exige um bucket S3 com versionamento, criptografia padrão e bloqueio de acesso público. O módulo [bootstrap](../main.tf) fica na raiz de `ourcar-shop-bootstrap`. Execute os comandos abaixo a partir dessa raiz. Se precisar de outro nome de bucket, copie `terraform.tfvars.example` para `terraform.tfvars` e informe um nome globalmente único.

```powershell
terraform init
terraform apply "-var-file=environments/prod.tfvars"
terraform output -raw bucket_name
```

Guarde o state local do bootstrap em armazenamento seguro e preserve o bucket entre testes.

## Inicialização das stacks

Em cada stack, crie um `backend.hcl` com o nome e a região do bucket e uma chave própria. Exemplo para `infra/01-network/backend.hcl`.

```hcl
bucket = "nome-do-bucket-bootstrap"
region = "us-east-1"
key    = "01-network/terraform.tfstate"
```

```powershell
terraform -chdir=infra/01-network init -backend-config=backend.hcl
Copy-Item infra/01-network/terraform.tfvars.example infra/01-network/terraform.tfvars
terraform -chdir=infra/01-network plan "-var-file=../../environments/prod.tfvars"
```

Informe em `backend.hcl` a região onde o bucket foi criado. O Terraform inicializa o backend antes de carregar os valores de `-var-file`. Para executar `apply` ou `destroy`, passe o mesmo arquivo de ambiente usado no `plan`.

Os mesmos valores podem ser passados separadamente com `-backend-config="bucket=..."`, `-backend-config="region=..."` e `-backend-config="key=..."`. O backend usa locking nativo do S3 com `use_lockfile = true`, sem tabela DynamoDB. A identidade do Terraform precisa listar o prefixo, ler e gravar o state e ler, gravar e excluir o objeto `.tflock`. Use buckets distintos ou chaves com prefixo de ambiente, como `prod/01-network/terraform.tfstate`, ao implantar mais de um ambiente.

As futuras stacks podem consultar os outputs por `terraform_remote_state` usando o bucket, a região e a chave da stack de origem. Conceda acesso ao state apenas às identidades que precisam dele.

## Rede e RDS

Informe duas AZs da região. O único NAT Gateway fica na primeira AZ e atende às duas subnets privadas. Para o VPC Link, configure o listener do ingress privado em TCP 80 ou 443. Associe o Security Group de EKS aos nodes ou workloads que precisam acessar o PostgreSQL.

Configure o mesmo valor efetivo de `rds_publicly_accessible` na rede e na stack de bancos. Se omitido na rede, o padrão é privado em `prod` e `production` e público para desenvolvimento e avaliação. No modo público, preencha `db_admin_allowed_cidrs` com os IPv4 administrativos autorizados em `/32`. A lista começa vazia e só libera os IPs inseridos.

## Ordem de implantação e desmontagem

As stacks disponíveis são `01-network`, [`02-databases`](02-databases/README.md) e [`03-messaging`](03-messaging/README.md). A tabela mostra a ordem prevista quando as cinco stacks estiverem implementadas.

| Operação | Ordem |
| --- | --- |
| `apply` | `01-network` → `02-databases` → `03-messaging` → `04-security-edge` → `05-compute-eks` |
| `destroy` | `05-compute-eks` → `04-security-edge` → `03-messaging` → `02-databases` → `01-network` |

Associe a integração privada do API Gateway após a criação do ingress e desassocie-a antes de destruir o compute. Entre testes, desligue o compute quando precisar preservar bancos e filas. O NAT Gateway e o RDS continuam gerando cobrança enquanto estiverem provisionados.
