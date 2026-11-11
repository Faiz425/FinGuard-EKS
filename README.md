# FinGuard — Cloud-Native EKS Platform

**FinGuard** is a portfolio project for building and operating a secure cloud-native application on Amazon EKS. The planned application is a small personal-finance tracker using synthetic demo data; the main focus is the platform around it: infrastructure as code, secure delivery, GitOps, HTTPS, and observability.

> **Status: Planning / project setup.** The application, Terraform infrastructure, pipelines, and cluster have not been implemented or deployed yet. The architecture below describes the intended design, not a live system.

## What this project demonstrates

The goal is to build a reproducible path from a code change to a monitored application running on Kubernetes:

- **Infrastructure as code:** reusable Terraform modules for the VPC, EKS, IAM, and supporting AWS resources.
- **Secure networking:** public load-balancer subnets and private worker-node subnets, with least-privilege IAM and security groups.
- **Automated delivery:** GitHub Actions for validation and security checks, image build and scanning, and Terraform planning/apply controls.
- **GitOps:** ArgoCD reconciles Kubernetes resources from the desired state in Git.
- **HTTPS and DNS:** NGINX Ingress, CertManager, and ExternalDNS integrate with Route 53 for TLS and DNS automation.
- **Observability:** Prometheus and Grafana provide cluster and application health visibility.

## FinGuard application

FinGuard is intended to be a modest, full-stack demo—not a real banking product. It will use **synthetic data only** and will not connect to banks, process payments, or store real financial information.

Planned features:

- View and filter synthetic transactions.
- Create, edit, and delete demo transactions.
- Set monthly category budgets and review spending summaries.
- Expose health, readiness, metrics, and release-version endpoints for Kubernetes and Prometheus.

The application scope is intentionally limited so the project can focus on reliable infrastructure and operations rather than unnecessary microservices or financial integrations.

## Target architecture

The diagram below is an **editable draw.io target design**, not a claim that the system is already deployed. Open the source in [diagrams.net](https://app.diagrams.net/) to inspect or edit it; the SVG is included as a GitHub-friendly preview.

[Editable draw.io source](docs/architecture.drawio) · [SVG preview](docs/architecture.svg)

![FinGuard target AWS EKS architecture](docs/architecture.svg)

### Deployment flow

1. A change is pushed to GitHub.
2. GitHub Actions runs tests and Terraform checks; application images are built and scanned before being pushed to ECR.
3. The desired image version is recorded in Git.
4. ArgoCD detects the Git change and reconciles the cluster to the declared state.
5. NGINX routes HTTPS traffic to FinGuard. CertManager manages the certificate, while ExternalDNS manages the Route 53 record.
6. Prometheus collects application and cluster metrics for Grafana dashboards.

Terraform changes are intended to use a reviewed plan and a gated apply. GitHub Actions should authenticate to AWS using OIDC rather than long-lived AWS access keys.

## Planned technology

| Area | Technology |
|---|---|
| Cloud and Kubernetes | AWS, Amazon EKS, Kubernetes |
| Infrastructure as code | Terraform |
| Ingress and packaging | NGINX Ingress Controller, Helm |
| DNS and certificates | Route 53, ExternalDNS, CertManager, Let’s Encrypt |
| CI and security | GitHub Actions, Checkov, Trivy |
| Container registry | Amazon ECR |
| GitOps | ArgoCD |
| Monitoring | Prometheus, Grafana |
| Application | FinGuard web application, API, and PostgreSQL using synthetic data |

## Repository contents

This repository is being built incrementally. At the current planning stage it contains:

- `README.md` — project overview, target architecture, and implementation plan.
- `PROJECT_BOARD.md` — rubric-aligned backlog and acceptance criteria.
- `.gitignore` — ignores local secrets and generated Terraform state.
- `docs/architecture.drawio` — editable diagrams.net architecture source.
- `docs/architecture.svg` — architecture preview embedded above.

The planned layout as implementation progresses:

```text
app/                    # FinGuard application and container build
infra/
  bootstrap/             # Remote Terraform state bootstrap
  envs/dev/              # Environment-specific Terraform configuration
  modules/               # Reusable AWS infrastructure modules
deploy/                  # Helm charts and Kubernetes platform configuration
argocd/                  # ArgoCD application definitions
.github/workflows/       # Terraform and application CI workflows
docs/                    # Architecture, operations, and verification evidence
PROJECT_BOARD.md         # Rubric-aligned project backlog
```

## Implementation roadmap

- [ ] Confirm prerequisites, region, domain availability, and cost plan.
- [ ] Build and test FinGuard locally with synthetic data.
- [ ] Implement Terraform modules and secure remote state.
- [ ] Deploy EKS networking and cluster foundations.
- [ ] Install NGINX Ingress, CertManager, ExternalDNS, and ArgoCD.
- [ ] Add CI workflows for Terraform, application tests, and security scans.
- [ ] Deploy FinGuard through ArgoCD and verify HTTPS and DNS.
- [ ] Install Prometheus/Grafana and document useful dashboards.
- [ ] Verify teardown and add final evidence and runbooks.

See [PROJECT_BOARD.md](PROJECT_BOARD.md) for detailed acceptance criteria.

## Cost and cleanup

AWS resources such as EKS, load balancers, NAT gateways, and storage can incur charges while running. Local development and validation should be used wherever possible. Any cloud deployment must have an estimate and teardown plan first; after testing, remove Kubernetes load balancers and workloads before destroying the Terraform-managed infrastructure. The project has not deployed AWS resources yet.

## Current setup

There are no application or infrastructure deployment commands yet because those components have not been implemented. Setup and verification instructions will be added alongside the code as each milestone is completed.
