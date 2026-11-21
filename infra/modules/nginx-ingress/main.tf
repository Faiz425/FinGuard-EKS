locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# ─── Providers (configured for EKS cluster) ───
provider "kubernetes" {
  host                   = var.cluster_endpoint
  cluster_ca_certificate = base64decode(var.cluster_ca_certificate)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", var.cluster_name]
  }
}

provider "helm" {
  kubernetes {
    host                   = var.cluster_endpoint
    cluster_ca_certificate = base64decode(var.cluster_ca_certificate)

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", var.cluster_name]
    }
  }
}

# ─── ServiceAccount with IRSA Annotation ───
resource "kubernetes_service_account" "aws_load_balancer_controller" {
  metadata {
    name      = "aws-load-balancer-controller"
    namespace = var.namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = var.nginx_ingress_role_arn
    }
  }
}

# ─── AWS Load Balancer Controller Helm Release ───
resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = var.chart_version
  namespace  = var.namespace

  timeout         = 300
  wait_for_jobs   = true
  cleanup_on_fail = true
  # Atomic ensures rollback on failure and avoids "operation in progress" errors
  atomic          = true
  # force_update removed to prevent recreate issues
  # reuse_values helps adopt existing release
  reuse_values    = true

  # Use pre-created ServiceAccount with IRSA
  set {
    name  = "serviceAccount.name"
    value = "aws-load-balancer-controller"
  }
  set {
    name  = "serviceAccount.create"
    value = "false"
  }

  # Cluster configuration
  set {
    name  = "clusterName"
    value = var.cluster_name
  }
  set {
    name  = "vpcId"
    value = var.vpc_id
  }

  # Replica count (dev: 1, prod: 2+)
  set {
    name  = "replicaCount"
    value = tostring(var.replica_count)
  }

  # Region (for AWS API calls)
  set {
    name  = "region"
    value = "eu-west-2"
  }

 # AWS Load Balancer Controller image repository
  set {
    name  = "image.repository"
    value = "602401143452.dkr.ecr.eu-west-2.amazonaws.com/amazon/aws-load-balancer-controller"
  }

  # Resource limits for dev
  set {
    name  = "resources.limits.cpu"
    value = "200m"
  }
  set {
    name  = "resources.limits.memory"
    value = "200Mi"
  }
  set {
    name  = "resources.requests.cpu"
    value = "100m"
  }
  set {
    name  = "resources.requests.memory"
    value = "100Mi"
  }

  # Disable IngressClass resource creation - don't set ingressClass (use chart defaults)
  # The chart creates IngressClass by default; we avoid setting it to prevent Go map string issue
  # set {
  #   name  = "ingressClass.enabled"
  #   value = "false"
  # }
  # set {
  #   name  = "ingressClass.name"
  #   value = "alb"
  # }

  depends_on = [kubernetes_service_account.aws_load_balancer_controller]
}

# ─── IngressClass for ALB ───
# Already created in cluster during previous apply - managed externally
# resource "kubernetes_manifest" "alb_ingress_class" {
#   manifest = {
#     apiVersion = "networking.k8s.io/v1"
#     kind       = "IngressClass"
#     metadata = {
#       name = "alb"
#       annotations = {
#         "ingressclass.kubernetes.io/is-default-class" = "true"
#       }
#     }
#     spec = {
#       controller = "ingress.k8s.aws/alb"
#     }
#   }
# }