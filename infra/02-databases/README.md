# 02-databases

O Terraform provisiona o RDS PostgreSQL 16 e duas tabelas DynamoDB. Após o primeiro `apply`, execute o [script SQL](sql/init-databases.sql) para criar os bancos e usuários das aplicações. Essa etapa só precisa ser repetida se a instância for recriada sem os dados anteriores.

## Acesso ao PostgreSQL

Confira a [configuração de rede e RDS](../README.md#rede-e-rds) antes de conectar. O PostgreSQL exige TLS. O RDS mantém um dia de backups automáticos e o [Terraform](rds.tf) exclui a instância sem snapshot final. **Antes de destruir a stack, salve os dados que precisam ser preservados.**

## Bootstrap único no DBeaver

1. Consulte os [outputs](outputs.tf) `rds_address`, `rds_port` e `rds_master_secret_arn`. Com uma identidade autorizada, obtenha as credenciais administrativas no Secrets Manager.
2. Conecte-se ao banco `postgres` usando o DNS do RDS, SSL `verify-full` e o [certificado da região](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html).
3. **Seção A** — Execute apenas essa seção com auto-commit, uma instrução por vez. Se houver erro, confira os objetos já criados antes de retomar do comando pendente.
4. **Seção B** — Abra uma conexão administrativa para cada banco da tabela e execute somente o bloco correspondente para configurar o schema.
5. **Seção C** — Volte a `postgres`, desative o histórico de consultas e substitua os quatro marcadores em um editor temporário. Use senhas aleatórias e distintas de pelo menos 20 caracteres, armazenadas nos [segredos de aplicação](../README.md#segredos-de-aplicação). Execute a seção sem registrar o SQL em logs e feche o editor sem salvar.
6. Confirme que cada usuário pode executar migrações no schema `public` do próprio banco e que o acesso aos outros três bancos de aplicação é negado.


| Serviço | Database | Usuário |
| --- | --- | --- |
| Register | `ourcar_shop_register_db` | `register_user` |
| Inventory | `ourcar_shop_inventory_db` | `inventory_user` |
| Sales | `ourcar_shop_sales_db` | `sales_user` |
| Payment | `ourcar_shop_payment_db` | `payment_user` |

## DynamoDB

As [duas tabelas](dynamodb.tf) usam capacidade sob demanda e TTL em `expiresAt` (segundos Unix).

| Tabela | Chave de partição | Uso |
| --- | --- | --- |
| `ourcar-shop-saga-state` | `sagaId` | Estado da SAGA e índice `status-paymentDeadline-index` com projeção `KEYS_ONLY` |
| `ourcar-shop-notification-delivery` | `messageId` | Deduplicação das notificações |
