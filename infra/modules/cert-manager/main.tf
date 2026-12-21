terraform {
  required_providers {
    kubernetes = { source = "hashicorp/kubernetes" }
    helm       = { source = "hashicorp/helm" }
  }
}

resource "kubernetes_namespace" "cert_manager" {
  metadata {
    name = var.namespace
  }
}

resource "kubernetes_service_account" "cert_manager" {
  metadata {
    name      = "cert-manager"
    namespace = kubernetes_namespace.cert_manager.metadata[0].name
  }
}

resource "helm_release" "cert_manager" {
  name          = "cert-manager"
  repository    = "https://charts.jetstack.io"
  chart         = "cert-manager"
  version       = var.chart_version
  namespace     = kubernetes_namespace.cert_manager.metadata[0].name
  timeout       = 600
  wait_for_jobs = true
  reset_values  = true
  values = [yamlencode({
    crds           = { enabled = true }
    serviceAccount = { create = false, name = kubernetes_service_account.cert_manager.metadata[0].name }
  })]
}

resource "kubernetes_manifest" "selfsigned_clusterissuer" {
  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "selfsigned-issuer"
    }
    spec = {
      selfSigned = {}
    }
  }
  depends_on = [helm_release.cert_manager]
}

# ─── CA ClusterIssuer (for dev - creates CA cert in cluster) ───
resource "kubernetes_manifest" "ca_clusterissuer" {
  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "ClusterIssuer"
    metadata = {
      name = "ca-issuer"
    }
    spec = {
      ca = {
        secretName = "finguard-root-ca"
      }
    }
  }
  depends_on = [kubernetes_manifest.root_ca]
}

# cert-manager creates and renews the CA certificate and its Secret.
resource "kubernetes_manifest" "root_ca" {
  manifest = {
    apiVersion = "cert-manager.io/v1"
    kind       = "Certificate"
    metadata = {
      name      = "finguard-root-ca"
      namespace = var.namespace
    }
    spec = {
      isCA       = true
      duration   = "8760h"
      commonName = "FinGuard Dev Root CA"
      secretName = "finguard-root-ca"
      privateKey = {
        algorithm      = "ECDSA"
        size           = 256
        rotationPolicy = "Never"
      }
      issuerRef = {
        name  = "selfsigned-issuer"
        kind  = "ClusterIssuer"
        group = "cert-manager.io"
      }
    }
  }
  depends_on = [kubernetes_manifest.selfsigned_clusterissuer]
}
