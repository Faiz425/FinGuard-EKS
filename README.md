# FinGuard — Cloud-Native EKS Platform

**FinGuard** is a portfolio project for building and operating a secure cloud-native application on Amazon EKS. The application is a personal-finance tracker using synthetic demo data; the main focus is the platform around it: infrastructure as code, secure delivery, GitOps, HTTPS, and observability.

> **Status: IMPLEMENTED & LOCALLY VALIDATED** — All Terraform modules, Helm charts, GitHub Actions workflows, and ArgoCD Applications are implemented and pass local validation. Ready for controlled AWS deployment.

## What this project demonstrates

The goal is to build a reproducible path from a code change to a monitored application running on Kubernetes:

- **Infrastructure as code:** reusable Terraform modules for the VPC, EKS, IAM, ECR, and supporting AWS resources.
- **Secure networking:** public load-balancer subnets and private worker-node subnets, with least-privilege IAM and security groups.
- **Automated delivery:** GitHub Actions for validation and security checks, image build and scanning, and Terraform planning/apply controls.
- **GitOps:** ArgoCD reconciles Kubernetes resources from the desired state in Git.
- **HTTPS and DNS:** NGINX Ingress, CertManager, and ExternalDNS integrate with Route 53 for TLS and DNS automation.
- **Observability:** Prometheus and Grafana provide cluster and application health visibility.

## FinGuard application

FinGuard is a modest, full-stack demo—not a real banking product. It uses **synthetic data only** and does not connect to banks, process payments, or store real financial information.

Features:

- View and filter synthetic transactions.
- Create, edit, and delete demo transactions.
- Set monthly category budgets and review spending summaries.
- Expose health, readiness, metrics, and release-version endpoints for Kubernetes and Prometheus.

The application scope is intentionally limited so the project can focus on reliable infrastructure and operations rather than unnecessary microservices or financial integrations.

## Architecture

### High-Level Architecture

```mermaid
flowchart TB
    subgraph AWS["AWS eu-west-2"]
        subgraph VPC["VPC (10.0.0.0/16)"]
            subgraph Private["Private Subnets (3 AZs)"]
                EKS_Nodes["EKS Worker Nodes (t3.medium)\n1-2 nodes"]
                App["FinGuard App (2 replicas)"]
                Prometheus["Prometheus + Grafana"]
                ArgoCD["ArgoCD"]
                CertMgr["CertManager"]
                ExtDNS["ExternalDNS"]
                NGINX_Priv["NGINX Ingress (NodePort)"]
            end
            subgraph Public["Public Subnets (2 AZs)"]
                VPCEndpoints["VPC Endpoints:\nS3, ECR API/DKR, Logs, EC2"]
                IGW["Internet Gateway"]
            end
        end
        Route53["Route 53 Private Zone\nfinguard.local"]
        ECR["ECR Repositories\nfinguard/app, finguard/nginx"]
        S3State["S3 State Bucket +\nDynamoDB Lock Table"]
    end

    Dev["Developer"] -->|Push| GH["GitHub Actions"]
    GH -->|OIDC| AWS
    GH -->|Build & Scan| ECR
    GH -->|Update Helm values| Git["Git Commit"]
    Git -->|GitOps| ArgoCD
    ArgoCD -->|Sync| EKS_Nodes
    NGINX_Priv -->|Route| App
    CertMgr -->|TLS| App
    ExtDNS -->|DNS| Route53
    Prometheus -->|Scrape| App
    Prometheus -->|Metrics| Grafana
```

### Network Architecture

```
VPC (10.0.0.0/16)
├── Private Subnets (3 AZs) - EKS Worker Nodes
│   ├── 10.0.1.0/24 (eu-west-2a)
│   ├── 10.0.2.0/24 (eu-west-2b)
│   └── 10.0.3.0/24 (eu-west-2c)
├── Public Subnets (2 AZs) - VPC Endpoints Only
│   ├── 10.0.101.0/24 (eu-west-2a)
│   └── 10.0.102.0/24 (eu-west-2b)
├── Internet Gateway
├── VPC Endpoints (no NAT Gateway):
│   ├── S3 (Gateway)
│   ├── ECR API (Interface)
│   ├── ECR DKR (Interface)
│   ├── CloudWatch Logs (Interface)
│   └── EC2 (Interface)
└── Security Groups:
    ├── EKS Cluster SG (443 from nodes + GitHub Actions IPs)
    └── EKS Nodes SG (All traffic within VPC)
```

## Technology Stack

| Area | Technology |
|------|------------|
| Cloud and Kubernetes | AWS, Amazon EKS 1.31, Kubernetes |
| Infrastructure as code | Terraform 1.10+, AWS Provider 5.x |
| Ingress and packaging | NGINX Ingress Controller (NodePort), Helm 3 |
| DNS and certificates | Route 53 Private Zone, ExternalDNS, CertManager, Self-signed CA |
| CI and security | GitHub Actions, Checkov, Trivy, Cosign keyless signing |
| Container registry | Amazon ECR (scan-on-push, lifecycle policies) |
| GitOps | ArgoCD (automated sync + prune + self-heal) |
| Monitoring | Prometheus, Grafana, Node Exporter, Kube State Metrics |
| Application | Python Flask, Gunicorn, Prometheus Client |

## Repository Structure

```text
FinGuard-EKS/
├── .github/workflows/
│   ├── pipeline1-terraform.yaml          # Terraform CI/CD (fmt, validate, checkov, plan, apply)
│   └── pipeline2-security-docker-k8s.yaml # DevSecOps + GitOps (scan, build, push, sign, ArgoCD)
├── app/                                   # FinGuard application source
│   ├── Dockerfile                         # Multi-stage, non-root, health checks
│   ├── requirements.txt                   # Python dependencies
│   └── app.py                             # Flask app with /health, /ready, /metrics
├── deploy/
│   ├── helm/finguard/                     # FinGuard Helm chart v0.1.0
│   │   ├── Chart.yaml
│   │   ├── values.yaml
│   │   └── templates/                     # Deployment, Service, Ingress, HPA, ServiceMonitor
│   └── argocd/
│       ├── applications/finguard.yaml     # FinGuard ArgoCD Application
│       ├── platform/platform.yaml         # Platform ArgoCD Application (ref)
│       └── platform-components/           # 4 platform component Applications
├── docs/
│   └── ARCHITECTURE.md                    # Complete architecture documentation
├── infra/
│   ├── bootstrap/main.tf                  # S3 backend + DynamoDB lock table
│   ├── envs/dev/main.tf                   # Root module (12 modules composed)
│   └── modules/
│       ├── vpc/                           # VPC, subnets, endpoints, SGs
│       ├── eks/                           # EKS 1.31, node group, IRSA
│       ├── iam/                           # 11 IRSA roles + 5 GitHub Actions roles
│       ├── ecr/                           # 2 repos, lifecycle, scanning
│       ├── nginx-ingress-controller/      # Community NGINX (NodePort)
│       ├── cert-manager/                  # Self-signed ClusterIssuer
│       ├── external-dns/                  # Private Route53 zone
│       ├── argocd/                        # ArgoCD + 2 Applications
│       └── monitoring/                    # kube-prometheus-stack (ECR mirrors)
├── k8s/base/                              # Legacy Kustomize (replaced by Helm)
├── PROJECT_BOARD.md                       # Rubric-aligned project backlog
├── AUDIT_REPORT.md                        # Comprehensive implementation audit
├── VALIDATION_REPORT.md                   # Local validation results
└── README.md                              # This file
```

## CI/CD Pipelines

### Pipeline 1: Terraform Infrastructure (`.github/workflows/pipeline1-terraform.yaml`)

**Triggers:** Push to `main` (infra/**) or `workflow_dispatch`

**Jobs:**
1. **Format & Validate** — `terraform fmt`, `terraform validate`
2. **Checkov Security Scan** — Terraform IaC scanning (JSON + SARIF)
3. **Terraform Plan** — `-detailed-exitcode`, plan artifact upload
4. **Terraform Apply** — Manual approval via GitHub Environment
5. **Terraform Destroy** — Manual approval via GitHub Environment

**OIDC Authentication:** All AWS steps use `audience: sts.amazonaws.com` with role-specific trust policies (`repo:Faiz425/FinGuard-EKS:*`).

### Pipeline 2: Security, Docker & Kubernetes (`.github/workflows/pipeline2-security-docker-k8s.yaml`)

**Triggers:** Push to `main` (app/**, k8s/**) or `workflow_dispatch`

**Jobs:**
1. **Security Scans** — Checkov (Terraform + K8s), Trivy FS
2. **Docker Build & Push** — Multi-stage build, Trivy image scan, ECR push, Cosign keyless sign
3. **GitOps Manifest Update** — Update Helm `values.yaml` with new image tag, commit to Git
4. **Post-Deploy Verification** — Wait for ArgoCD sync, verify application health

## GitOps Flow

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant GH as GitHub Actions
    participant ECR as Amazon ECR
    participant Git as Git Repository
    participant ArgoCD as ArgoCD
    participant K8s as EKS Cluster

    Dev->>GH: Push to main
    GH->>GH: Security scans (Checkov, Trivy FS)
    GH->>GH: Docker build + Trivy image scan
    GH->>ECR: Push image (tagged with git SHA)
    GH->>GH: Cosign keyless sign
    GH->>Git: Update deploy/helm/finguard/values.yaml (image.tag)
    Git->>ArgoCD: Detect change (polling/webhook)
    ArgoCD->>K8s: Sync FinGuard Application
    K8s-->>ArgoCD: Health status
    ArgoCD-->>Git: Update status
```

## Security Hardening

| Layer | Implementation |
|-------|---------------|
| **Container** | Non-root (UID 1000), read-only FS, dropped ALL capabilities, no privilege escalation |
| **Pod** | SecurityContext (fsGroup, runAsUser/Group), Pod Anti-Affinity, seccomp RuntimeDefault |
| **Network** | Private nodes, VPC Endpoints, Security Groups (least privilege) |
| **IAM** | IRSA for all components, least-privilege policies, OIDC with audience + subject claims |
| **Supply Chain** | Trivy image scan, Cosign keyless signing, Checkov IaC scan, SARIF upload to GitHub |
| **Runtime** | Falco (planned), EKS audit logging enabled |

## Local Validation

Run all validations locally before deploying:

```bash
# Terraform
cd infra/envs/dev
terraform fmt -check -recursive
terraform init -backend=false
terraform validate

# Security
checkov -d ../../../infra --framework terraform --compact --quiet
checkov -d ../../../k8s --framework kubernetes --compact --quiet
trivy fs --severity HIGH,CRITICAL --no-progress .

# Helm
helm lint ../../../deploy/helm/finguard
helm template finguard ../../../deploy/helm/finguard --namespace finguard

# Docker (requires Docker daemon)
cd ../../../app
docker build -t finguard:test .
docker run --rm -p 8080:8080 finguard:test
curl localhost:8080/health
curl localhost:8080/metrics
```

## AWS Prerequisites

Before deploying, ensure these exist in AWS account `113462084471` (eu-west-2):

1. **OIDC Provider:** `arn:aws:iam::113462084471:oidc-provider/token.actions.githubusercontent.com`
2. **S3 State Bucket:** `finguard-terraform-state-113462084471` (versioned, encrypted, lifecycle)
3. **DynamoDB Lock Table:** `terraform-locks` (for state locking)
4. **GitHub Actions IAM Roles** (5 roles with trust policy `repo:Faiz425/FinGuard-EKS:*`):
   - `finguard-dev-github-actions-tf-plan`
   - `finguard-dev-github-actions-tf-apply`
   - `finguard-dev-github-actions-tf-destroy`
   - `finguard-dev-github-actions-ecr-push`
   - `finguard-dev-github-actions-eks-deploy`

## Deployment

### 1. Bootstrap (run once)
```bash
cd infra/bootstrap
terraform init
terraform apply
```

### 2. Deploy Infrastructure
```bash
# Via GitHub Actions (recommended)
# Go to Actions → Pipeline 1 → Run workflow_dispatch
# environment: dev, action: plan
# Review plan, then run again with action: apply

# Or locally
cd infra/envs/dev
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

### 3. Configure kubectl
```bash
aws eks update-kubeconfig --name finguard-dev --region eu-west-2
```

### 4. Deploy Application (via ArgoCD)
ArgoCD Applications are deployed by Terraform. After cluster is ready:
```bash
# Access ArgoCD
kubectl port-forward -n argocd svc/argocd-server 8080:443
# Login: admin / <grafana_admin_password from TF output>
# Verify Applications: finguard, platform
```

### 5. Verify FinGuard
```bash
# Via NodePort (worker node public IP:30080)
curl http://<worker-node-ip>:30080/health
curl http://<worker-node-ip>:30080/metrics
```

## Cost Estimation

| Component | Monthly Cost (Est.) | Notes |
|-----------|---------------------|-------|
| EKS Control Plane | $73.00 | Fixed |
| Worker Node (1× t3.medium) | $30.00 | On-Demand |
| **No NAT Gateway** | **$0.00** | **Saves ~$45/mo** |
| **No ALB** (NodePort) | **$0.00** | **Saves ~$22/mo** |
| **No Public Domain** | **$0.00** | **Saves ~$0.50/mo** |
| ECR Storage (~1GB) | $0.10 | |
| S3 State + DynamoDB | <$0.50 | |
| Route53 Private Zone | $0.50 | |
| VPC Endpoints (5×) | $36.00 | Required for private nodes |
| CloudWatch Logs | ~$5.00 | |
| **Total Est.** | **~$145/month** | |

> **Note:** VPC Endpoints (~$36/mo) are required for private subnets without NAT Gateway. This is a deliberate architecture choice for the "private worker nodes" requirement.

## Budget Guardrails

- **Hard maximum:** £30/month (~$38)
- **Target:** £20/month (~$25)
- **Rules:**
  1. Deploy only for controlled testing windows (2-4 hours)
  2. Use single t3.medium node
  3. No NAT Gateway, no ALB, no public domain
  4. ECR lifecycle policies (keep 10 images, expire untagged in 1 day)
  5. S3 state bucket lifecycle (90 days)
  6. **IMMEDIATE TEARDOWN** after validation: `terraform destroy`

## Known Limitations

1. **No NAT Gateway** — Private nodes rely on VPC Endpoints for AWS API access. GitHub/Docker Hub access requires public subnet NAT or VPC Endpoint for `github.com` (not available).
2. **Self-signed TLS** — CertManager uses self-signed CA (`ca-issuer`). Browser will show certificate warning. For production, use Let's Encrypt with public domain.
3. **Private DNS only** — ExternalDNS manages `finguard.local` in private Route53 zone. Not publicly resolvable.
4. **NodePort exposure** — NGINX Ingress uses NodePort (30080/30443). Requires worker node public IP or SSH tunnel for access.
5. **EBS CSI Driver** — Required for gp3 PVC (Prometheus/Grafana). Installed via EKS addon (not in Terraform yet).
6. **No NetworkPolicies** — Planned for production hardening.

## Evidence for Assessment

| Criterion | Points | Evidence Location |
|-----------|--------|-------------------|
| Project Board & Tickets | 10 | `PROJECT_BOARD.md` |
| Terraform AWS Infrastructure | 15 | `infra/modules/`, `infra/envs/dev/main.tf` |
| NGINX Ingress Controller | 10 | `infra/modules/nginx-ingress-controller/` |
| Monitoring (Prometheus/Grafana) | 15 | `infra/modules/monitoring/` |
| Pipeline 1: Terraform CI/CD | 10 | `.github/workflows/pipeline1-terraform.yaml` |
| Pipeline 2: Security, Docker, K8s | 30 | `.github/workflows/pipeline2-security-docker-k8s.yaml` |
| ArgoCD GitOps (Bonus) | 15 | `infra/modules/argocd/`, `deploy/argocd/` |
| Architecture Diagrams (Bonus) | 10 | `docs/ARCHITECTURE.md` |
| Helm Chart (Bonus) | 10 | `deploy/helm/finguard/` |
| CertManager (Bonus) | 10 | `infra/modules/cert-manager/` |
| ExternalDNS (Bonus) | 10 | `infra/modules/external-dns/` |
| **Total** | **150** | |

## Cleanup

```bash
# 1. Delete Kubernetes LoadBalancer services (if any)
kubectl delete svc -n ingress-nginx ingress-nginx-controller

# 2. Delete PVCs
kubectl delete pvc -n monitoring --all
kubectl delete pvc -n argocd --all

# 3. Destroy Terraform infrastructure
cd infra/envs/dev
terraform destroy

# 4. Verify no billable resources remain
# - EKS clusters
# - EC2 instances
# - EBS volumes
# - Load Balancers
# - NAT Gateways
# - Elastic IPs
# - ECR images (clean up old)

# 5. Preserve: S3 state bucket, IAM OIDC provider, Route53 hosted zone
```

## License

MIT License - Portfolio project for educational purposes.