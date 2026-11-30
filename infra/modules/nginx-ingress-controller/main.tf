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

  timeout                    = 1200
  wait_for_jobs              = true
  cleanup_on_fail            = false
  force_update               = true
  atomic                     = false
  disable_openapi_validation = true

  # Controller configuration
  set {
    name  = "controller.replicaCount"
    value = tostring(var.replica_count)
  }

  # Use NodePort for external access without ALB (cost saving)
  # For production, would use LoadBalancer type with ALB
  set {
    name  = "controller.service.type"
    value = "NodePort"
  }

  # NodePort range (default 30000-32767)
  set {
    name  = "controller.service.nodePorts.http"
    value = "30080"
  }
  set {
    name  = "controller.service.nodePorts.https"
    value = "30443"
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
resource "kubernetes_manifest" "ingress_class" {
  manifest = {
    apiVersion = "networking.k8s.io/v1"
    kind       = "IngressClass"
    metadata = {
      name = "nginx"
      annotations = {
        "ingressclass.kubernetes.io/is-default-class" = "true"
      }
    }
    spec = {
      controller = "k8s.io/ingress-nginx"
    }
  }
  depends_on = [helm_release.nginx_ingress]
}