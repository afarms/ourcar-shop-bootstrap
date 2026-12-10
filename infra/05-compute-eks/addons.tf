provider "helm" {
  kubernetes {
    host                   = aws_eks_cluster.this.endpoint
    cluster_ca_certificate = base64decode(aws_eks_cluster.this.certificate_authority[0].data)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", aws_eks_cluster.this.name, "--region", var.aws_region]
    }
  }
}

resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  chart      = "metrics-server"
  repository = "https://kubernetes-sigs.github.io/metrics-server/"
  version    = "3.13.0"
  namespace  = "kube-system"
  atomic     = true
  timeout    = 600

  depends_on = [aws_eks_node_group.this]
}

resource "helm_release" "load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  chart      = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  version    = "1.14.1"
  namespace  = "kube-system"
  atomic     = true
  timeout    = 600

  values = [yamlencode({
    clusterName  = aws_eks_cluster.this.name
    region       = var.aws_region
    vpcId        = local.network.vpc_id
    enableShield = false
    enableWaf    = false
    enableWafv2  = false
    serviceAccount = {
      create = true
      name   = "aws-load-balancer-controller"
      annotations = {
        "eks.amazonaws.com/role-arn" = aws_iam_role.irsa["aws-load-balancer-controller"].arn
      }
    }
  })]

  depends_on = [aws_eks_node_group.this, aws_iam_role_policy.load_balancer_controller]
}
