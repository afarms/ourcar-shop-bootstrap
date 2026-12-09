# 03-messaging

A stack provisiona cinco filas SQS Standard e suas DLQs, com state próprio e criptografia SSE-KMS. A chave gerenciada pelo cliente tem rotação automática e alias `alias/ourcar-shop-messaging`.

## Terraform

Use o bucket criado pelo bootstrap. Nesta pasta, monte um `backend.hcl` com o bucket, a região e a chave do state.

```hcl
bucket = "nome-do-bucket-bootstrap"
region = "us-east-1"
key    = "03-messaging/terraform.tfstate"
```

Copie o exemplo do ambiente compartilhado para `environments/prod.tfvars` na raiz do repositório caso ainda não exista. Nesta pasta, use o `prod.tfvars` junto com o arquivo compartilhado. Os ajustes em `terraform.tfvars.example` são opcionais e podem ser copiados para `terraform.tfvars`.

```powershell
terraform init "-backend-config=backend.hcl"
terraform plan "-var-file=../../environments/prod.tfvars" "-var-file=prod.tfvars" -out=messaging.tfplan
terraform apply messaging.tfplan
```

## Consumo e redrive

Os outputs `queue_urls`, `queue_arns`, `dlq_urls` e `dlq_arns` usam o nome da fila principal como chave, inclusive nos mapas das DLQs. Por exemplo, `dlq_arns["notification-command-queue"]` identifica a DLQ de notificação.

Cada fila principal só redireciona para a DLQ do próprio par. A configuração inicial usa três recebimentos, quatro dias de retenção nas filas principais, 14 dias nas DLQs e long polling de 20 segundos nas filas principais. Todas as filas exigem HTTPS. Preserve o envelope original ao fazer redrive, pois os serviços usam seu identificador para deduplicação.

O timeout planejado da Notification Lambda é de 10 segundos, com janela de lote zero. A visibilidade padrão da fila é de 60 segundos e o Terraform valida a relação mínima de seis vezes o timeout planejado. Ao configurar o event source mapping, mantenha a função compatível com o valor desta stack. Caso habilite janela de lote, some a duração da janela à visibilidade necessária. A AWS recomenda pelo menos cinco recebimentos para filas usadas pela Lambda. O padrão deste projeto é três e pode ser ajustado em `max_receive_count`. [Configuração de SQS para Lambda](https://docs.aws.amazon.com/lambda/latest/dg/services-sqs-configure.html)

## KMS e IAM

A key policy habilita a administração e a delegação IAM pela conta e autoriza o serviço SQS para os ARNs das filas desta stack. Na fase 1.6, conceda `kms:Decrypt` na chave ao role de execução da Notification Lambda, junto às ações de consumo SQS na fila de notificação. O event source mapping usa esse role para consumir a fila criptografada. Para os Pods, conceda no role IRSA `kms:Decrypt` aos consumidores e `kms:Decrypt` e `kms:GenerateDataKey` aos produtores, com as ações SQS limitadas às filas de cada serviço. [Gerenciamento de chaves SQS](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-key-management.html)
