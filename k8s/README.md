# Publicação no Amazon EKS

A [base Kustomize](base/kustomization.yaml) reúne Register, Inventory, Sales, Orchestrator e Payment no namespace `ourcar-shop`. Cada serviço tem uma ServiceAccount com IRSA, um ConfigMap, um Deployment, um Service interno e um HPA. O [Ingress](base/ingress.yaml) encaminha as rotas HTTP pelo ALB interno.

## Publicar pelo GitHub Actions

Na primeira implantação, siga a [preparação do ambiente](../infra/README.md#preparação-do-ambiente). Em um ambiente já configurado, confirme que as cinco imagens estão no ECR e siga os passos abaixo.

1. Em **Actions → CD · Kubernetes manifests → Run workflow**, selecione a branch `main` e informe a tag de cada serviço. O padrão é `latest`. Para repetir uma versão específica, escolha as tags dos commits.
2. Para validar sem alterar o cluster, marque `dry_run`. A simulação usa o servidor se o namespace já existe ou o cliente na primeira implantação. Ela não lê os segredos de aplicação nem testa a inicialização dos pods.
3. Para publicar, execute com `dry_run=false` e confira o resultado dos cinco rollouts. Se o ALB for novo ou tiver sido recriado, siga a [ativação da borda](../infra/README.md#ordem-de-implantação-e-desmontagem).

## O que os workflows fazem

| Workflow | Execução |
| --- | --- |
| [CI](../.github/workflows/k8s-ci.yml) | Em PRs que alteram `k8s/**` ou o próprio workflow, renderiza a base com Kustomize e valida os manifestos e o [modelo de Secrets](examples/secrets.yaml.example) com Kubeconform. Também aceita execução manual. |
| [CD](../.github/workflows/k8s-cd.yml) | Lê os outputs das cinco stacks no S3, resolve as tags para digests no ECR e valida os manifestos renderizados. Na publicação, prepara o namespace e a CA do RDS, sincroniza quatro Secrets, aplica a base e aguarda até 300 segundos por Deployment. |

O CD procura o listener HTTP do ALB na porta 80 e registra o ARN no resumo da execução. Se o ALB ainda estiver em criação, o log mostra os comandos para consultar o ARN depois.

## Rotação de credenciais

Após atualizar uma senha de banco, a chave JWT ou o segredo do webhook no [Secrets Manager](../infra/README.md#segredos-de-aplicação), execute o CD para sincronizar os Secrets. Se o Deployment não gerar novos pods, reinicie apenas o Deployment afetado para recarregar as variáveis de ambiente.

As credenciais SMTP ficam no Secrets Manager `ourcar-shop/prod/notification-smtp`. O Register recebe apenas o identificador em `SMTP_SECRET_ID`.
