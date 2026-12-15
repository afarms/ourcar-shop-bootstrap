# 05-compute-eks

A stack cria cinco repositórios ECR, o EKS `ourcar-shop-prod` com nodes privados, Metrics Server, AWS Load Balancer Controller, IRSA e a Notification Lambda fora da VPC. Ela lê os states 01, 02 e 03 no bucket definido em `environments/state.tfvars.json`.

## Implantação

Use AWS CLI no mesmo perfil usado pelo Terraform. A identidade que cria o cluster recebe acesso administrativo inicial e o Helm usa `aws eks get-token`. Execute o Terraform de uma rede que alcance o endpoint privado ou configure `eks_public_access_cidrs` com o IPv4 público do operador em `/32`. Com a lista vazia e `endpoint_public_access = true`, o endpoint público aceita qualquer IPv4. Restrinja a lista aos CIDRs necessários.

A partir de `infra/05-compute-eks`:

```powershell
Copy-Item terraform.tfvars.example terraform.tfvars
..\Initialize-Backend.ps1 -Stack 05-compute-eks -Region us-east-1
terraform plan "-var-file=../../environments/prod.tfvars" "-var-file=prod.tfvars" "-var-file=../../environments/state.tfvars.json" -out=compute.tfplan
terraform apply compute.tfplan
```

Use a região real do bucket. O script configura a chave `05-compute-eks/terraform.tfstate`. O node group usa AL2023 x86_64, dois nodes `t3.medium` on-demand por padrão e limites de um a três nodes. Use tipos x86_64 compatíveis ao ajustar a lista. Os nodes usam o SG primário do cluster e o SG da rede autorizado a acessar o PostgreSQL. O ECR mantém as cinco imagens mais recentes por repositório. Publique tags únicas, como o SHA do commit.

## Service accounts e ingress

Os nomes das ServiceAccounts no namespace `ourcar-shop` correspondem às chaves de `irsa_role_arns`, com uma exceção. O Inventory usa a chave `inventory-service` e a ServiceAccount `ourcar-shop-inventory-service`. O ECR do Inventory usa a mesma chave de output e conserva o nome `ourcar-shop-inventory-service`. Os blocos `moved` preservam o ECR e a role IRSA ao mudar seus endereços no state. [Migração do Inventory](../../k8s/README.md#atualizar-a-chave-do-inventory)

Anote cada ServiceAccount com `eks.amazonaws.com/role-arn` e associe-a ao respectivo Deployment. A IRSA do Register permite ler o segredo SMTP para recuperação de senha.

O AWS Load Balancer Controller usa IRSA separada e a policy oficial da versão v2.14.1. O Metrics Server usa o chart oficial para publicar as métricas consumidas pelo HPA. [Instalação do controller](https://docs.aws.amazon.com/eks/latest/userguide/lbc-helm.html)

O Ingress `ourcar-shop-internal` usa ALB interno com alvos IP. O listener HTTP na porta 80 recebe tráfego do VPC Link. O CD Kubernetes informa o ARN do listener após o deploy.

Configure o ARN retornado em `eks_ingress_listener_arn` na stack `04-security-edge` e aplique essa stack. Antes do destroy do compute, redefina o valor para `null` e aplique a borda. Depois, remova o Service/Ingress enquanto o controller ainda está ativo e aguarde a remoção do load balancer. Esvazie os repositórios ECR se for destruir toda a stack. A função faz parte da stack. O segredo SMTP existente é externo ao ciclo de vida do Terraform.

## Lambda e envio SMTP

Aplique a stack 03 antes da 05. A fila de notificações usa visibilidade padrão de 270 s. A Lambda executa fora da VPC, com timeout de 45 s, lote unitário, falha parcial e logs por sete dias.

Register e Lambda usam Gmail SMTP com STARTTLS obrigatório em `smtp.gmail.com:587`, com credenciais do AWS Secrets Manager em `ourcar-shop/prod/notification-smtp`. A stack lê apenas os metadados do segredo existente. A role da Lambda e a IRSA do Register permitem `secretsmanager:GetSecretValue` somente no ARN desse segredo. Se houver chave KMS própria, `kms:Decrypt` fica limitado à chave, ao serviço regional e ao contexto do segredo. A identidade que executa o Terraform precisa de `secretsmanager:DescribeSecret`. Permita saída TCP 587 dos pods para o Gmail.

O Terraform cria o ZIP inicial e preserva o código publicado pelo CD. Publique o handler, valide o envio e reaplique com `notification_consumer_enabled = true`.
