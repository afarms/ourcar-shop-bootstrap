# 02-databases

A stack provisiona PostgreSQL 16 e duas tabelas DynamoDB on-demand. O RDS e o DynamoDB usam chaves KMS distintas com rotação automática. O Terraform provisiona a instância. O script SQL cria os quatro bancos e seus usuários após o apply.

## Terraform

1. Use o ambiente compartilhado `environments/prod.tfvars` da raiz do repositório. No arquivo local de variáveis da rede, defina `rds_publicly_accessible = true` e informe em `db_admin_allowed_cidrs` apenas os IPv4 administrativos autorizados, em `/32`. Aplique `01-network` antes desta stack.
2. Inicialize o backend com o script abaixo e use a região real do bucket. O arquivo compartilhado fornece o mesmo `state_bucket` ao remote state da rede em `01-network/terraform.tfstate`.

A partir de `infra/02-databases`, use os mesmos arquivos de variáveis em todas as operações.

```powershell
..\Initialize-Backend.ps1 -Stack 02-databases -Region us-east-1
terraform plan "-var-file=../../environments/prod.tfvars" "-var-file=prod.tfvars" "-var-file=../../environments/state.tfvars.json" -out=databases.tfplan
terraform apply databases.tfplan
```

O `prod.tfvars` desta stack habilita explicitamente o acesso público durante a avaliação acadêmica. A stack verifica se as subnets publicadas pela rede correspondem ao modo escolhido. O acesso público permite usar o DBeaver sem bastion e expõe o endpoint à internet. O SG restringe a entrada aos IPv4 autorizados, o PostgreSQL exige TLS e os dados em repouso usam KMS. Após a avaliação, remova os CIDRs administrativos da rede. Para encerrar o ambiente acadêmico, destrua esta stack antes da rede. A instância mantém um dia de backups e o destroy descarta o RDS sem snapshot final.

## Bootstrap único no DBeaver

1. Obtenha o DNS e a porta com `terraform output -raw rds_address` e `terraform output -raw rds_port`. No AWS Secrets Manager, leia o segredo referenciado por `terraform output -raw rds_master_secret_arn` com uma identidade autorizada.
2. No DBeaver, crie uma conexão PostgreSQL para o database `postgres` com esse DNS, porta e as credenciais do segredo. Configure o modo SSL `verify-full` e use o bundle de CA da região. Use o DNS do RDS para validar o hostname. [Certificados oficiais do RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html)
3. Abra [init-databases.sql](sql/init-databases.sql). Na conexão `postgres` com **auto-commit**, selecione só a seção **A** e execute a seleção como script, com cada instrução enviada separadamente e a execução interrompida em caso de erro. `CREATE DATABASE` exige execução fora de bloco transacional.
4. Crie uma conexão administrativa para cada database da tabela. Em cada conexão, execute apenas o bloco **B** correspondente. O bloco confere o database atual antes de alterar o schema.
5. De volta à conexão `postgres`, substitua os placeholders da seção **C** em um editor temporário por quatro senhas aleatórias e distintas de pelo menos 20 caracteres. Armazene-as em segredos separados no Secrets Manager. Execute somente a seção **C**. Mantenha o histórico de consultas do cliente desabilitado para esse passo e evite registrar o SQL com credenciais em logs. Feche o editor sem salvar. Os quatro logins são ativados juntos apenas após a validação das senhas.
6. Valide com cada usuário que a conexão ao próprio database funciona, que o schema `public` permite as migrations e que conexões aos outros três databases de aplicação falham. Se a seção A parar após criar parte dos objetos, verifique o que foi concluído e retome a partir do primeiro comando pendente.

| Serviço | Database | Usuário |
| --- | --- | --- |
| Register | `ourcar_shop_register_db` | `register_user` |
| Inventory | `ourcar_shop_inventory_db` | `inventory_user` |
| Sales | `ourcar_shop_sales_db` | `sales_user` |
| Payment | `ourcar_shop_payment_db` | `payment_user` |

Cada usuário tem `CONNECT` apenas no próprio banco de aplicação e `USAGE, CREATE` no seu schema `public`. Use `sslmode=verify-full` e a CA do RDS nas conexões dos serviços. O Terraform e o CI não precisam acessar a porta 5432 para provisionar a instância.

## Contrato do DynamoDB

- Em ambas as tabelas, grave `expiresAt` como `Number` em segundos Unix. O TTL elimina registros de forma assíncrona. Esse atributo fica nos itens e não faz parte das chaves ou índices.
- O índice `status-paymentDeadline-index` consulta itens ativos, por exemplo `status = WAITING_PAYMENT` e `paymentDeadline <= agora`. Grave `paymentDeadline` como RFC 3339 em UTC com a mesma precisão em todos os itens e nas consultas para preservar a ordenação. A projeção é `KEYS_ONLY`. O agendador consulta o item base e verifica o estado e a versão antes de avançar a decisão. O TTL dos temporizadores `EXPIRY#<sagaId>` serve à limpeza, enquanto os itens ativos mantêm o prazo consultável. [TTL no DynamoDB](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/time-to-live-ttl-before-you-start.html)

O segredo SMTP de Register e Lambda fica separado das credenciais de banco. A [stack 05](../05-compute-eks/README.md#lambda-e-envio-smtp) configura o acesso das duas roles.
