terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.10"
    }
  }

  backend "s3" {
    bucket       = "finguard-terraform-state-113462084471"
    key          = "envs/dev/stage2-k8s/terraform.tfstate"
    region       = "eu-west-2"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = "eu-west-2"
}

data "aws_eks_cluster" "current" {
  name = var.cluster_name
}

locals {
  cluster_endpoint = data.aws_eks_cluster.current.endpoint
  cluster_ca       = base64decode(data.aws_eks_cluster.current.certificate_authority[0].data)
  token_args       = ["eks", "get-token", "--cluster-name", var.cluster_name, "--region", "eu-west-2"]
  gateway_ns       = "envoy-gateway-system"
  envoy_version    = "v1.10.1"
  chart_dir        = "${path.module}/../../../../deploy/helm/platform-gateway"
}

provider "kubernetes" {
  host                   = local.cluster_endpoint
  cluster_ca_certificate = local.cluster_ca

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = local.token_args
  }
}

provider "helm" {
  kubernetes {
    host                   = local.cluster_endpoint
    cluster_ca_certificate = local.cluster_ca

    exec {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = local.token_args
    }
  }
}

module "cert_manager" {
  source        = "../../../modules/cert-manager"
  chart_version = "v1.22.0"
}

module "external_dns" {
  source                = "../../../modules/external-dns"
  external_dns_role_arn = var.external_dns_role_arn
  vpc_id                = var.vpc_id
  chart_version         = "1.24.0"
  domain_filter         = "finguard.local"
  txt_owner_id          = "finguard-dev"

  depends_on = [helm_release.gateway]
}

module "argocd" {
  source        = "../../../modules/argocd"
  chart_version = "10.20.12"
  repo_url      = var.gitops_repo_url
  repo_path     = "deploy/helm/finguard"
  git_revision  = var.gitops_revision

  depends_on = [helm_release.envoy_gateway]
}

module "monitoring" {
  source               = "../../../modules/monitoring"
  chart_version        = "96.8.2"
  grafana_admin_secret = "finguard-grafana-admin"
}

resource "kubernetes_namespace" "gateway" {
  metadata {
    name = local.gateway_ns
  }
}

# The chart installs its pinned Gateway API and Envoy CRDs before the controller.
resource "helm_release" "envoy_gateway" {
  name       = "envoy-gateway"
  repository = "oci://registry-1.docker.io/envoyproxy"
  chart      = "gateway-helm"
  version    = local.envoy_version
  namespace  = kubernetes_namespace.gateway.metadata[0].name
  timeout    = 600
}

resource "helm_release" "load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.8.0"
  namespace  = "kube-system"
  timeout    = 600
  values = [yamlencode({
    clusterName                 = var.cluster_name
    region                      = "eu-west-2"
    vpcId                       = var.vpc_id
    enableServiceMutatorWebhook = false
    createIngressClassResource  = false
    controllerConfig = {
      featureGates = { NLBGatewayAPI = false, ALBGatewayAPI = false, GatewayListenerSet = false, ServiceTypeLoadBalancerOnly = true }
    }
    serviceAccount = {
      annotations = { "eks.amazonaws.com/role-arn" = var.load_balancer_controller_role_arn }
    }
  })]
}

resource "helm_release" "gateway" {
  name      = "finguard-gateway"
  chart     = local.chart_dir
  namespace = kubernetes_namespace.gateway.metadata[0].name
  timeout   = 600

  # A change to a checked-in template must produce a change to the Helm release.
  values = [
    file("${local.chart_dir}/values-eks.yaml"),
    yamlencode({
      sourceRevision = sha256(join("", [for f in sort(tolist(fileset(local.chart_dir, "**"))) : filesha256("${local.chart_dir}/${f}")]))
      proxy = {
        serviceAnnotations = {
          "service.beta.kubernetes.io/aws-load-balancer-subnets" = join(",", var.private_subnet_ids)
        }
      }
    })
  ]

  depends_on = [
    helm_release.envoy_gateway,
    helm_release.load_balancer_controller,
    module.cert_manager,
    module.monitoring,
    module.argocd
  ]
}
