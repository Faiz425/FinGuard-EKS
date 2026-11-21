# FinGuard-EKS Audit Report

**Date:** 2026-11-21
**Auditor:** Senior DevOps Engineer
**Status:** PHASE 1 - COMPLETE AUDIT

---

## 1. EXECUTIVE SUMMARY

The FinGuard-EKS repository contains a well-structured Terraform foundation for an EKS platform, but several critical components are missing or misconfigured. The project has already incurred ~$22 USD in AWS costs, with a remaining budget of ~£8-15.

**Key Finding:** The EKS cluster has been destroyed, but the VPC, ECR repositories, IAM roles, and Terraform state bucket remain. The Terraform plan shows only monitoring and security group updates pending.

---

## 2. AWS RESOURCE INVENTORY (as of 2026-11-21)

### ✅ Resources Currently Running (INCURRING COSTS)

| Resource | ID/Name | Monthly Est. Cost | Notes |
|----------|---------|-------------------|-------|
| **VPC** | vpc-035c5bb0ebfca2cbf | $0 | 10.0.0.0/16, 2 AZs |
| **S3 VPC Endpoint** | vpce-07dc1da047fdfc226 | $0 | Gateway endpoint (free) |
| **ECR Repositories** | finguard-dev-app, finguard-dev-nginx | ~$0.10 | 2 repos, no images stored |
| **CloudWatch Log Group** | /aws/eks/finguard-dev/cluster | ~$0.50 | 185MB stored, no retention |
| **S3 State Bucket** | finguard-terraform-state-113462084471 | ~$0.01 | Versioned, 90-day lifecycle |
| **IAM Roles** | 17 roles | $0 | OIDC + IRSA roles |
| **Route 53 Hosted Zone** | threatlenslab.com | $0.50 | Public zone, not project-related |

**Total Ongoing Monthly Cost: ~$1.11/month**

### ❌ Resources NOT Running (Previously Destroyed)
- EKS Cluster (control plane: ~$73/month)
- EKS Managed Node Group (t3.medium: ~$30/month)
- NAT Gateway (NOT created - correctly avoided)
- Load Balancers (none)
- EC2 Instances (none)
- EBS Volumes (none)
- Elastic IPs (none)

### 📋 Terraform Plan Analysis
```
Plan: 2 to add, 1 to change, 0 to destroy.
  + module.monitoring.helm_release.kube_prometheus_stack
  + module.vpc.aws_security_group_rule.eks_cluster_from_nodes
  ~ module.vpc.aws_security_group.eks_nodes (ingress rules update)
```

---

## 3. REPOSITORY STRUCTURE ANALYSIS

### ✅ Working Components
- **Terraform Modules:** VPC, EKS, IAM, ECR, Monitoring (well-structured, reusable)
- **GitHub Actions:** Pipeline 1 (Terraform CI/CD) and Pipeline 2 (Security, Docker, K8s)
- **Application:** Python Flask app with Prometheus metrics, health endpoints
- **Dockerfile:** Multi-stage, non-root user, health checks
- **Kubernetes Base:** Kustomize deployment, service, ingress, namespace
- **Remote State:** S3 bucket with versioning, encryption, lifecycle

### ⚠️ Issues Identified

| Issue | Severity | File/Location |
|-------|----------|---------------|
| **ALB Controller ≠ NGINX Ingress** | CRITICAL | `infra/modules/nginx-ingress/` deploys AWS LB Controller, not NGINX |
| **NGINX Ingress Controller module unused** | HIGH | `infra/modules/nginx-ingress-controller/` exists but not in main.tf |
| **Kustomize image ref mismatch** | HIGH | `k8s/base/kustomization.yaml` uses `finguard/app` but ECR is `finguard-dev-app` |
| **No ArgoCD implementation** | MEDIUM | Not in Terraform or k8s |
| **No CertManager implementation** | MEDIUM | Not in Terraform or k8s |
| **No ExternalDNS implementation** | MEDIUM | Not in Terraform or k8s |
| **No FinGuard Helm chart** | MEDIUM | Using Kustomize instead of Helm |
| **No architecture diagrams** | LOW | docs/ empty |
| **README claims "planning" but infra exists** | LOW | README.md inaccurate |

### 🔧 Local Changes (Preserved)
- `infra/modules/vpc/main.tf` - Security group rule descriptions added
- `infra/modules/nginx-ingress/main.tf` - ALB controller config fixes
- `infra/modules/monitoring/main.tf` - Grafana storage class, webhook disable
- `infra/envs/dev/main.tf` - Module ordering, grafana password variable

---

## 4. IMPLEMENTATION PLAN

### PHASE 2 - LOCAL IMPLEMENTATION (No AWS Cost)

#### 2.1 Fix NGINX Ingress Controller Deployment
- **Action:** Use `nginx-ingress-controller` module (community NGINX) instead of `nginx-ingress` (ALB)
- **Files:** Update `infra/envs/dev/main.tf` to use correct module
- **Cost:** NodePort service (no ALB cost)

#### 2.2 Create FinGuard Helm Chart
- **Action:** Create `deploy/helm/finguard/` with Deployment, Service, Ingress, HPA
- **Files:** Chart.yaml, values.yaml, templates/
- **Benefit:** Proper Helm management per requirements

#### 2.3 Implement ArgoCD
- **Action:** Add ArgoCD Helm release to monitoring module or new module
- **Files:** New module or extend monitoring, ArgoCD Application manifests
- **Config:** GitHub repo access (public repo = no auth needed)

#### 2.4 Implement CertManager
- **Action:** Add CertManager Helm release with self-signed ClusterIssuer
- **Files:** New module or extend monitoring, Certificate resource
- **Config:** Self-signed for dev (no domain cost)

#### 2.5 Implement ExternalDNS
- **Action:** Add ExternalDNS with private Route53 zone
- **Files:** New module, Private Hosted Zone association with VPC
- **Config:** Use existing `threatlenslab.com` or create private zone

#### 2.5 Fix Kustomize/Helm Integration
- **Action:** Update k8s manifests to use Helm chart, fix image references
- **Files:** k8s/base/, deploy/helm/finguard/

#### 2.6 Create Architecture Diagrams
- **Action:** Mermaid diagrams in docs/
- **Files:** docs/architecture/*.md

#### 2.7 Update Documentation
- **Action:** README.md, PROJECT_BOARD.md reflect actual state
- **Files:** README.md, PROJECT_BOARD.md

---

### PHASE 3 - LOCAL VALIDATION (No AWS Cost)

| Check | Tool | Command |
|-------|------|---------|
| Terraform Format | terraform | `terraform fmt -check -recursive` |
| Terraform Validate | terraform | `terraform validate` |
| Checkov Scan | checkov | `checkov -d infra/` |
| Trivy FS Scan | trivy | `trivy fs --severity HIGH,CRITICAL .` |
| Helm Lint | helm | `helm lint deploy/helm/finguard` |
| Helm Template | helm | `helm template deploy/helm/finguard` |
| K8s Validate | kubectl | `kubectl apply --dry-run=client` |
| Docker Build | docker | `docker build -t finguard:test ./app` |
| App Tests | python | `cd app && python -m pytest` (if tests exist) |

---

### PHASE 4 - COST ANALYSIS FOR DEPLOYMENT

#### Estimated Deployment Costs (8-hour testing session)

| Resource | Hourly Cost | 8-Hour Cost | Monthly (if left running) |
|----------|-------------|-------------|---------------------------|
| **EKS Control Plane** | $0.10/hr | $0.80 | $73.00 |
| **t3.medium Node (1)** | $0.0416/hr | $0.33 | $30.37 |
| **EBS (20GB gp3)** | $0.0027/hr | $0.02 | $2.00 |
| **CloudWatch Logs** | ~$0.01/hr | $0.08 | $5.00 |
| **ECR Storage** | negligible | negligible | <$0.10 |
| **Route53 Private Zone** | $0.006/hr | $0.05 | $0.50 |
| **Total 8-Hour Session** | | **~$1.28** | |
| **Total Monthly (if not torn down)** | | | **~$111** |

**⚠️ BUDGET WARNING:** An 8-hour session costs ~$1.28. Full monthly cost if forgotten: ~$111. This EXCEEDS the remaining £8-15 budget if left running.

**Recommendation:** Deploy only for controlled testing window, then IMMEDIATELY destroy.

---

### PHASE 5 - DEPLOYMENT SEQUENCE (Upon Approval)

1. `terraform init` → `terraform plan` (review)
2. `terraform apply` (VPC, EKS, IAM, ECR) ~5-10 min
3. `aws eks update-kubeconfig`
4. Deploy NGINX Ingress Controller (Helm via Terraform)
5. Deploy CertManager, ExternalDNS, ArgoCD (Helm via Terraform)
6. Deploy Monitoring (Prometheus/Grafana) (Helm via Terraform)
7. Deploy FinGuard via ArgoCD (GitOps)
8. Verify all components
9. Collect evidence
10. **IMMEDIATE TEARDOWN:** `terraform destroy`

---

### PHASE 6 - EVIDENCE COLLECTION

| Requirement | Evidence Needed |
|-------------|-----------------|
| Terraform Infrastructure | `terraform show`, console screenshots |
| EKS Cluster | `kubectl get nodes`, `eksctl get cluster` |
| NGINX Ingress | `kubectl get pods -n ingress-nginx`, IngressClass |
| Ingress Routing | `curl` test via NodePort |
| ArgoCD | `argocd app get finguard`, sync status |
| CertManager | `kubectl get certificate`, TLS secret |
| ExternalDNS | `aws route53 list-resource-record-sets` |
| Prometheus | `kubectl port-forward`, targets UP |
| Grafana | Dashboard screenshots |
| Pipeline 1 | GitHub Actions run URL |
| Pipeline 2 | GitHub Actions run URL, ECR image |
| Checkov | SARIF upload, summary |
| Trivy | Scan results, SARIF |

---

### PHASE 7 - CLEANUP CHECKLIST

- [ ] Delete K8s LoadBalancer Services (if any created)
- [ ] Delete PVCs (monitoring, Grafana)
- [ ] `terraform destroy`
- [ ] Verify no EKS clusters
- [ ] Verify no EC2 instances
- [ ] Verify no EBS volumes
- [ ] Verify no Load Balancers
- [ ] Verify no NAT Gateways
- [ ] Verify no Elastic IPs
- [ ] Check CloudWatch Log Groups
- [ ] Check ECR images (clean up)
- [ ] **Preserve:** S3 state bucket, IAM OIDC provider, Route53 hosted zone

---

## 5. RECOMMENDED NEXT STEPS

1. **Approve this audit** - Confirm implementation plan
2. **I'll implement all Phase 2 items** (local code changes)
3. **Run Phase 3 validation** (all checks must pass)
4. **Present Phase 4 cost analysis** for your go/no-go decision
5. **If approved:** Execute Phase 5 deployment
6. **Collect Phase 6 evidence**
7. **Execute Phase 7 cleanup**

---

## 6. CRITICAL DECISIONS NEEDED

| Decision | Options | Recommendation |
|----------|---------|----------------|
| **NGINX Ingress exposure** | NodePort (free) vs ALB (~$18/mo) | NodePort for dev, document limitation |
| **ExternalDNS domain** | Private zone (free) vs public domain ($12/yr) | Private zone `finguard.local` in VPC |
| **ArgoCD access** | Public repo (no auth) vs private (token) | Public repo - no auth needed |
| **CertManager** | Self-signed (free) vs Let's Encrypt (needs domain) | Self-signed ClusterIssuer |
| **Monitoring persistence** | EBS (costs) vs emptyDir (free, lost on restart) | emptyDir for dev |

---

**Prepared by:** Senior DevOps Engineer
**Next Action:** Await approval to proceed with Phase 2 implementation