# Platform Components (ArgoCD Managed)

This directory contains ArgoCD Application manifests for platform components that should be managed by ArgoCD in a pure GitOps setup.

## Current Architecture Note

**IMPORTANT**: In the current implementation, these platform components are deployed by Terraform via `helm_release` resources in `infra/envs/dev/main.tf`:

- `nginx_ingress_controller` → NGINX Ingress Controller
- `cert_manager` → Cert-Manager
- `external_dns` → ExternalDNS
- `monitoring` → kube-prometheus-stack (Prometheus, Grafana, etc.)
- `argocd` → ArgoCD itself (bootstrapped by Terraform)

The ArgoCD `platform` Application (defined in `infra/modules/argocd/main.tf`) points to this directory. However, since Terraform already manages these components, enabling this Application would create **dual management conflicts**.

## Recommended GitOps Architecture

For a pure GitOps approach, the following should be managed by ArgoCD instead of Terraform:

1. Remove `helm_release` resources for platform components from Terraform
2. Keep only: VPC, EKS, IAM, ECR, S3 backend in Terraform
3. Bootstrap ArgoCD via Terraform (or manual install)
4. ArgoCD manages all Kubernetes resources via Applications in this directory

## Files in this Directory

- `cert-manager.yaml` - Cert-Manager Application
- `external-dns.yaml` - ExternalDNS Application
- `monitoring.yaml` - kube-prometheus-stack Application
- `nginx-ingress.yaml` - NGINX Ingress Controller Application

These are provided for reference and future migration to pure GitOps.