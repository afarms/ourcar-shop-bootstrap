# 05-compute-eks

A stack provisiona o cluster `ourcar-shop-prod`, cinco repositórios ECR e a Lambda de notificações. Para provisionar o ambiente, siga o [guia de infraestrutura](../README.md#preparação-do-ambiente).

## Acesso e capacidade do EKS

O [cluster](eks.tf) mantém o endpoint privado ativo. O [perfil de produção](prod.tfvars) também habilita o endpoint público para os runners do GitHub. Com `eks_public_access_cidrs` vazio, qualquer IPv4 pode alcançar esse endpoint. Restrinja os CIDRs quando as origens forem conhecidas e preserve o acesso dos runners.

O Helm usa `aws eks get-token`. Se a role do workflow não criou o cluster, verifique a EKS Access Entry e as permissões antes de atualizar os componentes.

| Componente | Configuração |
| --- | --- |
| Nós privados | Amazon Linux 2023 x86_64, dois nós `t3.medium` por padrão e limites de um a três |
| Metrics Server | Fornece as métricas usadas pelo HPA |
| AWS Load Balancer Controller | Usa IRSA própria e cria o ALB interno a partir do Ingress `ourcar-shop-internal` |
| [ECR](ecr.tf) | Mantém as cinco imagens mais recentes por repositório. Para reimplantar um commit, confirme que a imagem ainda existe. |

## Identidade dos pods

O [CD Kubernetes](../../k8s/README.md#publicar-pelo-github-actions) usa os outputs `irsa_role_arns` e `ecr_repository_urls` para preencher os manifestos. No Inventory, a chave dos dois mapas é `inventory-service`, enquanto a ServiceAccount e o repositório ECR se chamam `ourcar-shop-inventory-service`.

## Lambda e envio SMTP

O [Terraform](lambda_notification.tf) cria o ZIP inicial e preserva o código publicado pelo CD. A Lambda roda fora da VPC, processa uma mensagem por invocação e informa falhas por item ao SQS. O timeout é de 45 segundos e a retenção dos logs é de sete dias.

`oucar-shop-register-service` e `ourcar-shop-notification-lambda` leem o [segredo SMTP](../README.md#segredos-de-aplicação) com suas próprias roles. O Register precisa de saída TCP na porta 587 para o Gmail. Antes de ativar o consumidor, publique o código da função e valide o envio conforme a [ordem de implantação](../README.md#ordem-de-implantação-e-desmontagem).

## Antes de destruir a stack

1. [Desconecte a borda](../README.md#ordem-de-implantação-e-desmontagem) antes de remover o Ingress.
2. Remova o Ingress enquanto o controller estiver ativo e aguarde a exclusão do ALB.
3. Preserve as imagens necessárias fora dos repositórios que serão destruídos e esvazie os cinco ECRs.

A destruição da stack remove a Lambda e mantém o segredo SMTP, criado separadamente.
