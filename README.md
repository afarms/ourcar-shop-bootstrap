# OurCar Shop

API de revenda de veículos.<br>
Administradores gerenciam o catálogo e registram a retirada. <br>
Compradores cadastrados consultam o estoque, reservam uma unidade por meio do pedido e recebem o código de pagamento simulado por e-mail.

| Repositório | Responsabilidade |
| --- | --- |
| [Bootstrap](https://github.com/afarms/ourcar-shop-bootstrap) | Infraestrutura AWS, manifests EKS e procedimentos de publicação |
| [Inventory](https://github.com/afarms/ourcar-shop-inventory-service) | Catálogo, disponibilidade, reserva, venda e liberação |
| [Register](https://github.com/afarms/ourcar-shop-register-service) | Identidade, autenticação e dados cadastrais, de faturamento e retirada |
| [Sales](https://github.com/afarms/ourcar-shop-sales-service) | Pedidos, autorização por proprietário, desistência e retirada |
| [Orchestrator](https://github.com/afarms/ourcar-shop-orchestrator) | Estados, prazos e compensações da compra (SAGA)|
| [Payment](https://github.com/afarms/ourcar-shop-payment-service) | Cobrança, webhook e estorno simulados |
| [Notification Lambda](https://github.com/afarms/ourcar-shop-notification-lambda) | E-mails de pagamento, retirada e cancelamento |

* O Inventory cadastra modelo por marca, modelo e ano e unidade por placa, cor e preço. 
* A edição pode reatribuir o modelo da unidade disponível. 
* As listas de disponíveis e vendidas ordenam do menor ao maior preço. 
* O Register guarda CPF, nome, e-mail, telefone, endereço de faturamento e documento de retirada. 
* O Payment emite o código mock com o valor da reserva, e o e-mail cadastrado recebe o código. 
* Os dados de faturamento e retirada ficam no Register.

## Arquitetura AWS

```mermaid
flowchart LR
  C[Comprador / ADMIN / gateway mock] --> API[HTTP API]
  API --> VPC[VPC Link]
  VPC --> ALB[ALB interno]
  subgraph EKS[Amazon EKS]
    R[Register]
    I[Inventory]
    S[Sales]
    O[Orchestrator]
    P[Payment]
  end
  ALB --> R & I & S & P
  R & I & S & P --> DB[(RDS PostgreSQL)]
  I & S & O & P <--> Q[SQS + DLQs]
  O --> D[(DynamoDB)]
  Q --> L[Notification Lambda]
  L --> D
  L & R --> SMTP[Gmail SMTP com STARTTLS]
  L & R --> SM[AWS Secrets Manager]
  ECR[ECR] -. imagens .-> EKS
```

| Serviço | Motivo da escolha |
| --- | --- |
| HTTP API, VPC Link e ALB interno | Borda gerenciada com JWT e roteamento por path até os serviços privados. |
| EKS e ECR | Executam os cinco serviços Java em contêineres, com HPA e imagens rastreáveis por commit, fácil entendimento e o time já possui experiência com escala horizontal utilizando esses recursos.  |
| RDS PostgreSQL | Transações e locks para catálogo, contas, pedidos e cobrança. Uma instância com quatro bancos e usuários dedicados, recursos poderosos de atomicidade e benefício do ACID. |
| DynamoDB | Estado versionado da SAGA, operações condicionais, índice de prazos e deduplicação de notificações com TTL. |
| SQS Standard e DLQs | Desacoplam etapas, absorvem reentregas e isolam mensagens que excedem as tentativas. |
| AWS Lambda | Processa lotes sob demanda e informa ao SQS quais itens precisam de nova tentativa, implementação simples e escalável e fácil transformar em um micro serviço no futuro se necessário |
| SMTP externo | Gmail SMTP com STARTTLS obrigatório em `smtp.gmail.com:587` para recuperação de senha e avisos de compra. A conta autenticada envia para o endereço cadastrado. |

O Register e a Lambda leem `ourcar-shop/prod/notification-smtp` no Secrets Manager. A role da Lambda e a IRSA do Register permitem `secretsmanager:GetSecretValue` somente no ARN desse segredo.

## Compra e SAGA orquestrada

### Por que escolhi a SAGA orquestrada?

A compra envolve três serviços com bancos próprios. O Sales registra o pedido, o Inventory reserva o veículo e o Payment processa a cobrança. Escolhi a SAGA porque cada serviço pode concluir sua transação local e, se uma etapa falhar, compensar as operações já realizadas.

Preferi a orquestração à coreografia porque a ordem das compensações depende do estágio da compra. Se o comprador desistir após o pagamento, por exemplo, o Orchestrator aguarda a confirmação do estorno ou da ausência de cobrança antes de liberar o veículo e, só então, solicita o cancelamento do pedido.

Minha familiaridade com a implementação de orquestradores também pesou na escolha. Centralizar a máquina de estados no Orchestrator facilita acompanhar cada compra pelo `sagaId`, identificar pendências e testar cenários de falha sem distribuir as regras do fluxo entre os serviços.

### Máquina de estados da compra

```mermaid
stateDiagram-v2
  [*] --> STARTED: pedido de comprador autenticado
  STARTED --> WAITING_PAYMENT: unidade reservada / emitir código
  WAITING_PAYMENT --> CONFIRMING_SALE: aprovação via webhook
  CONFIRMING_SALE --> WAITING_PICKUP: estoque vendido e pedido confirmado
  WAITING_PICKUP --> COMPLETED: ADMIN registra retirada
  STARTED --> CANCELING: indisponibilidade ou desistência
  WAITING_PAYMENT --> CANCELING: recusa, prazo ou desistência
  CONFIRMING_SALE --> CANCELING: desistência antes da retirada
  WAITING_PICKUP --> CANCELING: desistência vence a disputa com retirada
  CANCELING --> CANCELED: compensações confirmadas
```

O Inventory confirma a venda antes de o Sales liberar a retirada. Quando o administrador registra a retirada, o pedido passa para `REMOVED` e a SAGA para `COMPLETED`.

### Falhas, concorrência e compensações

| Cenário | Resultado |
| --- | --- |
| Dois compradores disputam a unidade | O Inventory aceita uma reserva. O pedido concorrente recebe VEHICLE_UNAVAILABLE e é cancelado. |
| Pagamento recusado ou expirado | PAYMENT_DECLINED vem do webhook. PAYMENT_EXPIRED vem do agendador de prazo. A SAGA cancela a cobrança quando aplicável, libera a reserva e cancela o pedido. |
| Cliente desiste antes da retirada | CUSTOMER_CANCELED inicia compensações conforme o estado. Se a compra foi paga, a liberação do veículo vendido aguarda o estorno simulado ou confirmação de ausência de cobrança. |
| Aprovação tardia | A decisão encerrada é preservada e o pagamento tardio segue reconciliação e estorno mock. |

## Segurança na nuvem

| Controle | Uso e justificativa |
| --- | --- |
| Secrets Manager | RDS guarda o segredo mestre. O CD lê credenciais dos usuários de aplicação, chave RSA do Register e segredo HMAC do Payment e injeta os valores via Kubernetes Secrets. |
| AWS KMS | Criptografa RDS, DynamoDB, filas SQS e DLQs em repouso. As roles de mensageria usam a chave autorizada via SQS regional. |
| IAM, IRSA e OIDC | ServiceAccounts e role da Lambda recebem acessos delimitados por fila, tabela e serviço. Os deploys usam credenciais temporárias via OIDC. |
| VPC, sub-redes e Security Groups | Sub-redes públicas dão saída via NAT aos nodes privados. O ALB é interno. O RDS público no ambiente acadêmico restringe o acesso administrativo a IPv4 /32, além do tráfego autorizado dos nodes. |
| JWT e autorização da aplicação | O API Gateway valida o JWT do Register por issuer, audiência e JWKS. Register, Inventory e Sales aplicam papéis e propriedade conforme a rota. O webhook tem HMAC sobre o corpo, tolerância de timestamp e deduplicação de evento. |

## Relatório de segurança de dados

| Serviço | Dados armazenados | Classificação |
| --- | --- | --- |
| Register · PostgreSQL | Conta, CPF, nome, e-mail, telefone, endereço de faturamento, documento de retirada, papel, subject, hash Argon2id e hash de código de recuperação. | PII e credenciais restritas ao domínio Register. |
| Inventory · PostgreSQL | Marca, modelo, ano, placa, cor, preço, estado, vínculos de estoque e registros de processamento. | Catálogo e dados operacionais. Placa e vínculos têm acesso restrito. |
| Sales · PostgreSQL | Pedidos, subject, UUID do comprador, preço, estados, chaves de idempotência e inbox/outbox. | IDs vinculáveis a pessoa. A outbox contém e-mail no evento de criação. |
| Orchestrator · DynamoDB | Snapshot, contexto e revisão da SAGA, incluindo e-mail, prazo e comandos pendentes. | PII e dados operacionais de compra. |
| Payment · PostgreSQL | Valor, código/link mock, status, e-mail, dados de webhook e inbox/outbox. | PII e dados de pagamento restritos. O fluxo simulado não coleta cartão. |
| Notification · DynamoDB | ID do envelope, estado de entrega, lease e TTL. | Metadados operacionais. A fila transporta e-mail e conteúdo. O log de falha omite o conteúdo e o endereço. |

- Cada serviço relacional usa seu banco e usuário. A API só encaminha as rotas declaradas. Health checks e processamento assíncrono ficam no tráfego interno.
- A API pública usa HTTPS, o RDS exige TLS com verify-full e as filas rejeitam transporte inseguro. O trecho VPC Link → ALB usa HTTP interno. O SMTP exige STARTTLS e verifica o certificado do servidor. Os logs de erro de envio omitem credenciais, endereços, códigos e links.
- CloudWatch recebe os access logs da HTTP API e os logs da Lambda. IDs e revisões em pedidos, estados, inbox e outbox apoiam a auditoria operacional. Esse conjunto tem escopo de rastreabilidade do fluxo.

| Risco | Controle implementado e ponto de atenção |
| --- | --- |
| Acesso indevido ou vazamento de segredo | Papéis, autorização por subject, segregação de banco e segredos fora do Git. Revisar periodicamente permissões de automação, CIDRs administrativos e rotação de JWT/HMAC. |
| E-mail incorreto ou PII em logs | Usar destinatários de teste controlados e diagnósticos por IDs/tipos de erro. O cadastro permite login sem verificar a posse do endereço. Em uso real, reavaliar o canal de entrega e a confirmação de posse. |
| Corrida de reserva ou retirada | Lock de linha, vínculo por SAGA/pedido e validação dos estados. Sales serializa desistência e retirada. |
| Perda, duplicidade ou reordenação SQS | Inbox/outbox, revisão, ID estável em retry, confirmação após commit e DLQ. A Lambda pode repetir um envio se o aceite ocorrer antes de uma falha de persistência. |
| Falha parcial ou dados acumulados | A SAGA espera confirmações e retoma por retry. Monitorar atraso, DLQs e SAGAs pendentes. Definir retenção das outboxes que armazenam PII e ensaiar recuperação do RDS. |
| Falha no envio de e-mail | A entrega é independente da confirmação da venda. Verifique `SKIPPED`, falhas do lote e DLQ. Em caso de falha de autenticação, confira a Senha de App no Secrets Manager e a autorização das roles. |

## Observabilidade, qualidade e publicação

- O Actuator fornece probes internas e o Metrics Server alimenta o HPA. Os Deployments têm tags Datadog. Para habilitar o Datadog, instale o Operator, disponibilize a chave `api-key` no Secret `datadog-secret` do namespace `datadog` e aplique o [Datadog Agent](k8s/monitoring/datadog-agent.yaml) separadamente do CD.
- Nos cinco serviços Java, o GitHub Actions executa os testes, gera o relatório de cobertura com o JaCoCo e envia a análise ao SonarQube Cloud. A publicação depende da aprovação do Quality Gate.
- O Bootstrap valida os manifestos Kubernetes com o Kubeconform e a Notification Lambda executa os testes com `unittest`. Os workflows desses dois repositórios não incluem o scanner do SonarQube Cloud.

### Ordem de provisionamento e publicação

1. Confira os [pré-requisitos do ambiente](infra/README.md#preparação-do-ambiente) e prepare o backend S3.
2. Aplique [01-network](infra/01-network/) e [02-databases](infra/02-databases/), depois inicialize os bancos e os segredos.
3. Aplique, nesta ordem, [03-messaging](infra/03-messaging/), [04-security-edge](infra/04-security-edge/) e [05-compute-eks](infra/05-compute-eks/).
4. Publique as imagens e o ZIP da Lambda e execute o [CD do Kubernetes](k8s/README.md#publicar-pelo-github-actions).
5. Reaplique [04-security-edge](infra/04-security-edge/) com o listener e, após validar a entrega, habilite o consumidor em [05-compute-eks](infra/05-compute-eks/).
