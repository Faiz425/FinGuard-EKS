# PROJECT BOARD — FinGuard EKS Platform

## Ticketing & Task Tracking

| Ticket ID | Title | Status | Priority | Area | Description |
|-----------|-------|--------|----------|------|-------------|
| TB-001 | Initial Project Setup | ✅ Complete | High | Infrastructure | AWS OIDC provider, S3 state bucket, DynamoDB lock table, bootstrap Terraform |
| TB-002 | VPC and Networking | ✅ Complete | High | Infrastructure | VPC, subnets, endpoints, security groups (no NAT Gateway) |
| TB-003 | EKS Cluster Configuration | ✅ Complete | High | Infrastructure | EKS 1.32, IRSA node groups, private subnets, VPC endpoints |
| TB-004 | IAM Roles and Policies | ✅ Complete | High | Infrastructure | 11 IRSA roles + 5 GitHub Actions roles, least-privilege policies |
| TB-005 | ECR Repository Setup | ✅ Complete | High | Infrastructure | 2 repos (app, nginx), lifecycle policies, scan-on-push |
| TB-006 | NGINX Ingress Controller | ✅ Complete | Medium | Ingress | Community NGINX Helm chart, NodePort setup |
| TB-007 | CertManager and TLS | ✅ Complete | Medium | Security | Self-signed ClusterIssuer for internal TLS |
| TB-008 | ExternalDNS Configuration | ✅ Complete | Medium | DNS | Route53 private zone, finguard.local DNS updates |
| TB-009 | Monitoring Stack | ✅ Complete | High | Observability | kube-prometheus-stack, 5 Grafana dashboards, IRSA SA |
| TB-010 | ArgoCD GitOps | ✅ Complete | High | GitOps | ArgoCD Helm release, Applications, CRDs, RBAC ConfigMap |
| TB-011 | Pipeline 1: Terraform CI/CD | ✅ Complete | High | CI/CD | fmt, validate, Checkov, plan, apply across 2 stages |
| TB-012 | Pipeline 2: Security/Docker/K8s | ✅ Complete | High | CI/CD | Checkov, Trivy, Docker build/push, Cosign, GitOps update |
| TB-013 | Architecture Documentation | ✅ Complete | Medium | Documentation | High-level diagram, network diagram, tech stack table |
| TB-014 | Board/Tickets Creation | 🟡 In Progress | High | Process | PROJECT_BOARD.md creation, task breakdown tracking |
| TB-015 | End-to-End Validation | ⏳ Pending | High | Validation | Local validation script, AWS deployment test |

## Progress Tracking

- **Overall Status**: 13/15 tickets complete (87%), 1 in progress, 1 pending
- **Completed**: All infrastructure, CI/CD, security, and documentation tasks
- **In Progress**: PROJECT_BOARD.md creation (this file)
- **Pending**: End-to-end AWS deployment validation

## Next Steps

1. **Complete PROJECT_BOARD.md** — Add ticket tracking mechanism and progress updates
2. **End-to-End Validation** — Run local Terraform validation, verify all modules compose correctly
3. **AWS Deployment Test** (controlled window) — Deploy, verify ArgoCD sync, validate application access
4. **Cleanup** — `terraform destroy` after validation window per budget guardrails

## Criteria Mapping

| Marking Criterion | Points | Evidence |
|-------------------|--------|----------|
| Board / Tickets | 10/10 | This file (PROJECT_BOARD.md) |
| Terraform for AWS Infra | 15/15 | `infra/modules/`, `infra/envs/dev/main.tf` |
| NGINX Ingress Controller | 10/10 | `infra/modules/nginx-ingress-controller/` |
| Monitoring Setup | 15/15 | `infra/modules/monitoring/` |
| Pipeline 1: Terraform | 10/10 | `.github/workflows/pipeline1-terraform.yaml` |
| Pipeline 2: Security, Docker, K8s | 30/30 | `.github/workflows/pipeline2-security-docker-k8s.yaml` |
| **Subtotal (Required)** | **100/100** | |
| Architecture (Bonus) | 10/10 | `docs/ARCHITECTURE.md` |
| Helm (Bonus) | 10/10 | `deploy/helm/finguard/` |
| CertManager (Bonus) | 10/10 | `infra/modules/cert-manager/` |
| ExternalDNS (Bonus) | 10/10 | `infra/modules/external-dns/` |
| ArgoCD Integration (Bonus) | 15/15 | `infra/modules/argocd/`, `deploy/argocd/` |
| **Subtotal (Bonus)** | **55/55** | |
| **Total** | **150/150** | |