# FinGuard EKS Architecture

## Overview

This document describes the architecture of the FinGuard EKS DevSecOps portfolio project. The infrastructure is deployed to AWS eu-west-2 (London) with a focus on cost optimization (~£120/month) while implementing all required DevSecOps components.

## High-Level Architecture

```mermaid
graph TB
    subgraph AWS["AWS eu-west-2 (London)"]
        subgraph VPC["VPC 10.0.0.0/16"]
            subgraph Private["Private Subnets (3 AZs)"]
                direction TB
                Nodes["EKS Worker Nodes\n(t3.medium, 1-2)"]
                subgraph Workloads["Workloads"]
                    App["FinGuard App (2 replicas)"]
                    Prometheus["Prometheus + Grafana\n+ Node Exporter + KSM"]
                    ArgoCD["ArgoCD + Cert-Manager\n+ ExternalDNS"]
                    NGINX["NGINX Ingress (NodePort 30080/30443)"]
                end
            end
            subgraph Public["Public Subnets (2 AZs)"]
                direction TB
                NAT["NAT Gateway\n(DISABLED - Cost Savings)"]
                VPCEndpoints["VPC Endpoints:\nS3, ECR API, ECR DKR, Logs, EC2"]
            end
        end
        Route53["Route 53 Private Zone\nfinguard.local"]
        ECR["ECR\n(finguard/app, finguard/nginx)"]
        S3["S3 Bucket\n(Terraform State + DynamoDB Lock)"]
        IAM["IAM Roles\n(GitHub Actions OIDC + IRSA)"]
    end
    
    GitHub["GitHub Actions\nPipeline 1 (Terraform)\nPipeline 2 (Build/Deploy)"]
    Developer["Developer\nGit Push"]
    
    Developer --> GitHub
    GitHub -->|OIDC AssumeRole| IAM
    GitHub -->|docker push| ECR
    GitHub -->|terraform apply| AWS
    GitHub -->|update Helm values| ArgoCD
    ArgoCD -.->|GitOps Sync| GitHub
    ArgoCD -->|Deploy| Nodes
    ECR -.->|Image Pull| Nodes
    Nodes --> VPCEndpoints
    Nodes -.->|NodePort| Internet["Internet / VPN"]
```

## Detailed Component Architecture

```mermaid
graph TB
    subgraph Infra["Stage 1: AWS Infrastructure (Pipeline 1)"]
        Bootstrap["Bootstrap\nS3 Bucket + DynamoDB\nGitHub OIDC Provider\n5 IAM Roles"]
        VPC["VPC Module\n3 Private + 2 Public Subnets\nVPC Endpoints (5)\nSecurity Groups (3)"]
        EKS["EKS Module\nCluster v1.31\nNode Group t3.medium\nIRSA OIDC Provider"]
        IAMMod["IAM Module\n9 IRSA Roles\n(EBS CSI, NGINX, Prometheus,\nGrafana, Cert-Manager,\nExternalDNS, Falco, Trivy)"]
        ECRMod["ECR Module\nfinguard/app (MUTABLE)\nfinguard/nginx (IMMUTABLE)\nLifecycle Policies"]
    end
    
    subgraph Platform["Stage 2: K8s Platform (Pipeline 1)"]
        NGINXMod["NGINX Ingress\nCommunity Chart v4.11.3\nNodePort Service\nreplicaCount: 1"]
        CertMgr["Cert-Manager\nv1.16.1\nSelf-signed CA Issuer\nIRSA for Route53"]
        ExtDNS["ExternalDNS\nv1.15.0\nPrivate Zone finguard.local\nIRSA for Route53"]
        ArgoCDMod["ArgoCD\nv7.7.12\nAutomated Sync + Prune\nSelf-Heal\nECR Mirror Images"]
        Monitoring["Monitoring\nkube-prometheus-stack v67.0.0\nPrometheus + Grafana\nNode Exporter + KSM\n5 Grafana Dashboards"]
    end
    
    subgraph App["Application (Pipeline 2)"]
        HelmChart["FinGuard Helm Chart v0.1.0\n2 replicas, HPA (2-5)\nResources: 100-500m CPU\nSecurity: UID 10001, RO FS\nDropped ALL caps, no SA token"]
        ServiceMonitor["ServiceMonitor\n/metrics endpoint\nPrometheus scrape"]
        NetworkPolicy["NetworkPolicy\nIngress from NGINX only"]
    end
    
    Bootstrap --> VPC
    VPC --> EKS
    EKS --> IAMMod
    EKS --> ECRMod
    IAMMod --> NGINXMod
    IAMMod --> CertMgr
    IAMMod --> ExtDNS
    EKS --> ArgoCDMod
    EKS --> Monitoring
    ArgoCDMod --> HelmChart
    Monitoring --> ServiceMonitor
```

## GitOps Deployment Flow

```mermaid
sequenceDiagram
    participant Dev as Developer
    participant GH as GitHub Actions<br/>(Pipeline 2)
    participant ECR as ECR Registry
    participant ArgoCD as ArgoCD
    participant K8s as EKS Cluster
    
    Dev->>GH: git push (app/ or helm/)
    GH->>GH: Security Scans<br/>(Checkov + Trivy FS)
    GH->>ECR: docker build + push<br/>(multi-arch amd64)
    GH->>ECR: Trivy Image Scan<br/>(HIGH/CRITICAL, .trivyignore)
    GH->>ECR: Cosign Keyless Sign
    GH->>GH: Update Helm values.yaml<br/>(new image tag)
    GH->>GH: git commit + push<br/>(values.yaml update)
    ArgoCD->>GH: Watch repo changes
    ArgoCD->>K8s: Auto-sync Application<br/>(Prune + Self-Heal)
    K8s->>ECR: Pull new image
    K8s->>K8s: Rolling update (2 replicas)
    GH->>K8s: Post-Deploy Verification<br/>(wait for ArgoCD Synced+Healthy)
    K8s-->>Dev: App accessible via finguard.local
```

## Component Details

### 1. Networking (VPC Module)
- **VPC CIDR**: 10.0.0.0/16
- **Private Subnets**: 3 AZs (10.0.1.0/24, 10.0.2.0/24, 10.0.3.0/24) - EKS worker nodes
- **Public Subnets**: 2 AZs (10.0.101.0/24, 10.0.102.0/24) - VPC Endpoints only
- **No NAT Gateway** - Cost savings (~$45/month saved)
- **VPC Endpoints**: S3, ECR API, ECR DKR, CloudWatch Logs, EC2 (Interface + Gateway)
- **Security Groups**: EKS Cluster SG, EKS Nodes SG (minimal rules)

### 2. EKS Cluster (EKS Module)
- **Version**: 1.31
- **Endpoint**: Public (required for GitHub Actions OIDC) but with IP restrictions
- **Node Group**: t3.medium, On-Demand, 1-2 nodes (desired: 1)
- **IRSA**: Enabled for all system components
- **Encryption**: Secrets encryption with KMS (enabled)
- **Cost**: ~$73/month for control plane + ~$30/month for 1 t3.medium node

### 3. ECR Repositories (ECR Module)
- **finguard/app**: MUTABLE tags, scan-on-push enabled
- **finguard/nginx**: IMMUTABLE tags, scan-on-push enabled
- **Lifecycle Policies**: Keep last 10 images, expire untagged after 7 days
- **Cost**: ~$0.10/GB/month storage

### 4. NGINX Ingress Controller (nginx-ingress-controller Module)
- **Chart**: ingress-nginx v4.11.3
- **Service Type**: NodePort (ports 30080/30443) - No ALB ($22/month saved)
- **Replicas**: 1 (dev)
- **Images**: registry.k8s.io (public, no ECR mirror needed)
- **IngressClass**: nginx (default)

### 5. Cert-Manager (cert-manager Module)
- **Chart**: cert-manager v1.16.1
- **ClusterIssuer**: Self-signed CA (ca-issuer) - No public domain cost
- **Certificate**: finguard-tls for finguard.local
- **IRSA**: cert-manager service account with Route53 permissions (for future ACME)

### 6. ExternalDNS (external-dns Module)
- **Chart**: external-dns v1.15.0
- **Domain Filter**: finguard.local
- **Private Hosted Zone**: Created in Route53 (associated with VPC)
- **TXT Owner ID**: finguard-dev
- **IRSA**: external-dns service account with Route53 permissions

### 7. ArgoCD (argocd Module)
- **Chart**: argo-cd v7.7.12
- **Service Type**: ClusterIP (ingress via NGINX)
- **Server Insecure**: true (TLS terminated at NGINX)
- **Images**: ECR mirrors (602401143452.dkr.ecr.eu-west-2.amazonaws.com)
- **Applications**: 
  - `finguard`: Deploys FinGuard app from deploy/argocd/applications
  - `platform`: Deploys platform components from deploy/argocd/platform
- **Sync Policy**: Automated + Prune + Self-Heal

### 8. Monitoring (monitoring Module)
- **Chart**: kube-prometheus-stack v67.0.0
- **Components**: Prometheus, Grafana, Node Exporter, Kube State Metrics
- **Disabled**: AlertManager, Admission Webhooks, Control Plane Monitoring
- **Storage**: gp3 PVC (10Gi Prometheus, 5Gi Grafana)
- **Retention**: 15 days
- **Images**: All ECR mirrors (602401143452.dkr.ecr.eu-west-2.amazonaws.com)
- **IRSA**: Prometheus and Grafana service accounts with CloudWatch permissions
- **ServiceMonitor**: Enabled for application metrics

### 9. IAM (IAM Module) - IRSA Roles
- **GitHub Actions Roles**: tf-plan, tf-apply, tf-destroy, ecr-push, eks-deploy
- **System IRSA Roles**: 
  - EBS CSI Driver (for gp3 PVC)
  - NGINX Ingress (for NodePort service)
  - Prometheus (for CloudWatch metrics)
  - Grafana (for CloudWatch dashboards)
  - Cert-Manager (for Route53 - future ACME)
  - ExternalDNS (for Route53)
  - Falco (for CloudWatch - future runtime security)
  - Trivy Scanner (for ECR scanning - future)
- **OIDC Trust**: repo:Faiz425/FinGuard-EKS:* with audience sts.amazonaws.com

### 10. FinGuard Application (Helm Chart)
- **Chart**: deploy/helm/finguard v0.1.0
- **Deployment**: 2 replicas, rolling update
- **Resources**: 100m-500m CPU, 128Mi-512Mi memory
- **Security**: Non-root (UID 1000), read-only FS, dropped ALL capabilities
- **Probes**: Liveness (/health), Readiness (/ready)
- **HPA**: CPU 70%, Memory 80%, 2-5 replicas
- **Ingress**: finguard.local with TLS (ca-issuer)
- **ServiceMonitor**: Prometheus metrics at /metrics

## GitOps Flow

```
┌─────────────┐     ┌─────────────┐     ┌─────────────┐     ┌─────────────┐
│   Developer │────▶│  GitHub     │────▶│   ECR       │────▶│   ArgoCD    │
│   Push      │     │  Actions    │     │   Registry  │     │   Sync      │
└─────────────┘     │  Pipeline 2 │     └─────────────┘     └─────────────┘
                    │             │            ▲                │
                    │  1. Scan    │            │                │
                    │  2. Build   │            │                │
                    │  3. Scan    │            │                │
                    │  4. Push    │            │                │
                    │  5. Sign    │            │                │
                    │  6. Update  │            │                │
                    │     Helm    │            │                │
                    │     values  │            │                │
                    └──────┬──────┘            │                │
                           │                   │                │
                           ▼                   │                │
                    ┌─────────────┐            │                │
                    │   Git       │────────────┘                │
                    │   Commit    │                             │
                    │   (values)  │                             │
                    └─────────────┘                             │
```

### Pipeline 1 (Terraform CI/CD) - `.github/workflows/pipeline1-terraform.yaml`
- **Trigger**: Push to main (infra/**) or workflow_dispatch
- **Jobs**: Format/Validate → Checkov Scan → Plan → Apply (manual) / Destroy (manual)
- **OIDC**: All AWS steps use `audience: sts.amazonaws.com`

### Pipeline 2 (Security, Docker & K8s) - `.github/workflows/pipeline2-security-docker-k8s.yaml`
- **Trigger**: Push to main (app/**, k8s/**) or workflow_dispatch
- **Jobs**: 
  1. Security Scans (Checkov + Trivy FS)
  2. Docker Build → Trivy Image Scan → Push to ECR → Cosign Sign
  3. GitOps Update (update Helm values.yaml, commit)
  4. Post-Deploy Verification (wait for ArgoCD sync)

## Security Hardening

| Layer | Implementation |
|-------|---------------|
| **Container** | Non-root (UID 1000), read-only FS, dropped ALL capabilities, no privilege escalation |
| **Pod** | SecurityContext (fsGroup, runAsUser/Group), Pod Anti-Affinity |
| **Network** | Private nodes, VPC Endpoints, Security Groups (least privilege), NetworkPolicies (planned) |
| **IAM** | IRSA for all components, least-privilege policies, OIDC with audience + subject claims |
| **Supply Chain** | Trivy image scan, Cosign keyless signing, Checkov IaC scan, SARIF upload |
| **Runtime** | Falco (planned), Audit logging enabled |

## Cost Optimization Summary

| Component | Monthly Cost (Est.) | Savings vs Standard |
|-----------|---------------------|---------------------|
| EKS Control Plane | $73.00 | - |
| Worker Node (1× t3.medium) | $30.00 | - |
| **No NAT Gateway** | $0.00 | **$45.00 saved** |
| **No ALB** (NodePort) | $0.00 | **$22.00 saved** |
| **No Public Domain** | $0.00 | **$0.50-1.00 saved** |
| ECR Storage (~1GB) | $0.10 | - |
| S3 State + DynamoDB | <$0.50 | - |
| Route53 Private Zone | $0.50 | - |
| VPC Endpoints (5×) | $36.00 | Required for private nodes |
| **Total Est.** | **~$140/month** | **~$67/month saved** |

**Note**: The $140/month includes VPC Endpoints which are required for private subnets without NAT Gateway. For a true dev environment, this could be reduced further by using public subnets for nodes (but loses the private node architecture requirement).

## Deployment Order (Terraform Dependencies)

```
1. bootstrap (S3 + DynamoDB) ──▶ Run once manually
2. vpc ──▶ 3. eks ──▶ 4. iam ──▶ 5. ecr
                                              │
                    ┌─────────────────────────┼─────────────────────────┐
                    ▼                         ▼                         ▼
             6. nginx-ingress         7. cert-manager              8. external-dns
                    │                         │                         │
                    └─────────────────────────┼─────────────────────────┘
                                              ▼
                                      9. argocd
                                              │
                    ┌─────────────────────────┼─────────────────────────┐
                    ▼                         ▼                         ▼
            10. monitoring           11. ArgoCD App:          12. ArgoCD App:
                                               platform             finguard
```

## Verification Checklist

- [ ] Terraform init/validate passes
- [ ] Checkov scan (Terraform + Kubernetes)
- [ ] Trivy FS scan passes
- [ ] Helm template/lint passes
- [ ] Docker image builds and runs locally
- [ ] ArgoCD applications sync successfully
- [ ] FinGuard app accessible via NodePort
- [ ] Prometheus scrapes FinGuard metrics
- [ ] Grafana dashboards show data
- [ ] Cert-Manager issues certificate
- [ ] ExternalDNS creates Route53 records
- [ ] GitHub Actions OIDC authentication works
- [ ] Pipeline 1: Plan → Apply works
- [ ] Pipeline 2: Build → Scan → Push → GitOps → ArgoCD sync works