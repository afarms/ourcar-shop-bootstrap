# 05-compute-eks

A stack cria cinco repositórios ECR, o EKS `ourcar-shop-prod` com nodes privados, Metrics Server, AWS Load Balancer Controller, IRSA e a Notification Lambda fora da VPC. Ela lê os quatro states anteriores no bucket definido em `environments/state.tfvars.json`.

## Implantação

Use AWS CLI no mesmo perfil usado pelo Terraform. A identidade que cria o cluster recebe acesso administrativo inicial e o Helm usa `aws eks get-token`. Execute o Terraform de uma rede que alcance o endpoint privado ou configure `eks_public_access_cidrs` com o IPv4 público do operador em `/32`. Com a lista vazia, a API do Kubernetes fica privada. Preencha também `ses_sender_email` em `terraform.tfvars`.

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

Anote cada ServiceAccount com `eks.amazonaws.com/role-arn` e associe-a ao respectivo Deployment. O Register usa o App Client para `SignUp` e a role IRSA para consultar o usuário e atribuir o grupo `CUSTOMER` após a confirmação. Restrinja esse caminho de atribuição ao grupo `CUSTOMER` no serviço. O grupo `ADMIN` deve ser atribuído por uma operação administrativa. O IAM não autoriza `SignUp`, que usa o ID do App Client. [API SignUp do Cognito](https://docs.aws.amazon.com/botocore/latest/reference/services/cognito-idp/client/sign_up.html)

O AWS Load Balancer Controller usa IRSA separada e a policy oficial da versão v2.14.1. O Metrics Server usa o chart oficial para publicar as métricas consumidas pelo HPA. [Instalação do controller](https://docs.aws.amazon.com/eks/latest/userguide/lbc-helm.html)

Na fase 4, o Service do ingress HTTP deverá usar `loadBalancerClass: service.k8s.aws/nlb` e um NLB interno na porta 80. O NLB encaminha TCP ao componente que roteia os paths HTTP. Configure as anotações `service.beta.kubernetes.io/aws-load-balancer-scheme: internal`, `service.beta.kubernetes.io/aws-load-balancer-nlb-target-type: ip`, `service.beta.kubernetes.io/aws-load-balancer-security-groups` com o output `ingress_frontend_security_group_id` e `service.beta.kubernetes.io/aws-load-balancer-manage-backend-security-group-rules: "true"`. O SG frontal aceita tráfego somente do SG do VPC Link em TCP 80. O controller gerencia as regras necessárias para alcançar os targets.

Após publicar o Service, use o DNS reportado por ele para obter o listener:

```powershell
$dns = kubectl -n ourcar-shop get service "nome-do-service-do-ingress" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
$lbArn = aws elbv2 describe-load-balancers --region us-east-1 --query "LoadBalancers[?DNSName=='$dns'].LoadBalancerArn | [0]" --output text
aws elbv2 describe-listeners --region us-east-1 --load-balancer-arn $lbArn --query 'Listeners[?Port==`80`].ListenerArn | [0]' --output text
```

Configure o ARN retornado em `eks_ingress_listener_arn` na stack `04-security-edge` e aplique essa stack. Antes do destroy do compute, redefina o valor para `null` e aplique a borda. Depois, remova o Service/Ingress enquanto o controller ainda está ativo e aguarde a remoção do load balancer. Esvazie os repositórios ECR se for destruir toda a stack. A função e a identidade SES também fazem parte deste destroy.

## Lambda e SES

A função é criada com timeout de 10 segundos, sem VPC e com logs de sete dias. O ZIP de bootstrap é gerado por `archive_file`. O placeholder devolve todos os itens como falhas, e o event source mapping começa desativado para preservar as mensagens.

Confirme a identidade pelo link recebido no e-mail do remetente. No sandbox, use também destinatários verificados ou o simulador do SES. A confirmação depende do titular da caixa postal. [Identidades e sandbox do SES](https://docs.aws.amazon.com/ses/latest/dg/verify-addresses-and-domains.html)

Na fase 3.4, o CD publica o ZIP funcional, mantendo o ponto de entrada `handler.handler`. O Terraform ignora mudanças no ZIP e no hash para preservar o código publicado pelo CD. Após essa publicação e a validação do SES, defina `notification_consumer_enabled = true` e reaplique. Mantenha a política de falha parcial de lote e a visibilidade de pelo menos 60 segundos na fila.
