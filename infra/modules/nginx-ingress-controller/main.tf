locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# ─── Namespace ───
resource "kubernetes_namespace" "ingress_nginx" {
  metadata {
    name = var.namespace
    labels = {
      name = var.namespace
    }
  }
}

# ─── NGINX Ingress Controller Helm Release ───
resource "helm_release" "nginx_ingress" {
  name       = "ingress-nginx"
  repository = "https://kubernetes.github.io/ingress-nginx"
  chart      = "ingress-nginx"
  version    = var.chart_version
  namespace  = var.namespace

  # Increased timeout: 15 minutes (900s) with NO atomic rollback
  # Disable atomic to preserve resources on failure for debugging
  timeout                    = 900
  wait_for_jobs              = true
  atomic                     = false
  cleanup_on_fail            = false
  force_update               = true
  disable_openapi_validation = true

  # Controller configuration
  set {
    name  = "controller.replicaCount"
    value = tostring(var.replica_count)
  }

  # Publish an internal AWS NLB hostname for Ingress status and ExternalDNS.
  set {
    name  = "controller.service.type"
    value = "LoadBalancer"
  }
  set {
    name  = "controller.service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-type"
    value = "nlb"
  }
  set {
    name  = "controller.service.annotations.service\\.beta\\.kubernetes\\.io/aws-load-balancer-internal"
    value = "true"
    type  = "string"
  }

  # Resource limits for dev
  set {
    name  = "controller.resources.limits.cpu"
    value = "200m"
  }
  set {
    name  = "controller.resources.limits.memory"
    value = "200Mi"
  }
  set {
    name  = "controller.resources.requests.cpu"
    value = "100m"
  }
  set {
    name  = "controller.resources.requests.memory"
    value = "100Mi"
  }

  # Disable admission webhook to avoid TLS cert issues
  set {
    name  = "controller.admissionWebhooks.enabled"
    value = "false"
  }

  # Publish service for external IP detection
  set {
    name  = "controller.publishService.enabled"
    value = "true"
  }

  # Use registry.k8s.io images (public, accessible from public subnets)
  set {
    name  = "controller.image.registry"
    value = "registry.k8s.io"
  }
  set {
    name  = "controller.image.image"
    value = "ingress-nginx/controller"
  }
  set {
    name  = "controller.image.tag"
    value = "v1.11.3"
  }
  set {
    name  = "controller.image.digest"
    value = ""
  }

  # Default backend image
  set {
    name  = "defaultBackend.image.registry"
    value = "registry.k8s.io"
  }
  set {
    name  = "defaultBackend.image.image"
    value = "defaultbackend-amd64"
  }
  set {
    name  = "defaultBackend.image.tag"
    value = "1.5"
  }

  depends_on = [kubernetes_namespace.ingress_nginx]
}

# ─── IngressClass ───
# Managed by the ingress-nginx helm chart; do not manage separately to avoid conflicts.