# FinGuard on Amazon EKS

[![Amazon EKS](docs/assets/badges/amazon-eks.svg)](#architecture)
[![Terraform](docs/assets/badges/terraform.svg)](#infrastructure-as-code)
[![GitHub Actions](docs/assets/badges/github-actions.svg)](#cicd-and-gitops)
[![Argo CD](docs/assets/badges/argo-cd.svg)](#cicd-and-gitops)
[![Prometheus](docs/assets/badges/prometheus.svg)](#observability)
[![Grafana](docs/assets/badges/grafana.svg)](#observability)

FinGuard is a financial risk and fraud simulation console for investigating synthetic payments and security incidents. I deployed it on Amazon EKS to build and verify the infrastructure, release and monitoring workflows around a private Kubernetes application.

I decommissioned the temporary AWS environment after verifying the deployment. The console still runs locally without an AWS account. [Run FinGuard locally](#running-locally) · [Deployment evidence](docs/screenshots/INDEX.md)

## Engineering highlights

- Provisioned AWS and Kubernetes in two Terraform stages with versioned S3 state and separate lock files.
- Released digest-pinned container images with Checkov and Trivy checks, Cosign signing, Argo CD reconciliation and post-deployment verification.
- Validated the private TLS endpoint and confirmed database readiness on a single FinGuard replica with a bound, encrypted gp3 EBS volume.
- Verified FinGuard's Prometheus scrape target and captured Grafana dashboards for application requests and Kubernetes resource usage.

## Contents

[Engineering highlights](#engineering-highlights) · [Application overview](#application-overview) · [Architecture](#architecture) · [Application showcase](#application-showcase) · [Technology stack](#technology-stack)

[Infrastructure as Code](#infrastructure-as-code) · [CI/CD and GitOps](#cicd-and-gitops) · [Security](#security) · [Observability](#observability) · [Engineering challenges](#engineering-challenges-and-solutions)

[Running locally](#running-locally) · [Deployment guide](#deployment-guide) · [Repository structure](#repository-structure) · [Design decisions and limitations](#design-decisions-and-limitations) · [Author](#author)

## Application overview

Start by registering a demo workspace. The dashboard shows payment activity, risk distribution and recent incidents. The workspace saves simulations and investigation decisions to SQLite so you can return to them after signing in again.

- **Run a simulation.** The Simulation Lab generates synthetic payments and security events for scenarios such as account takeover and authorised push payment fraud. It records the run and any cases raised by the detection rules.
- **Investigate a payment.** Review how each rule contributed to a payment's risk score, examine related telemetry such as an unfamiliar login and record a simulated decision to approve, flag, hold or reject the payment.
- **Respond to an incident.** Review the evidence and suggested response, assign the case, add investigation notes and record containment or resolution. The case timeline and workspace audit log record those actions.

## Architecture

![FinGuard on AWS showing two public-subnet EKS workers, an internal load balancer across two private subnets, Argo CD, Prometheus, Grafana and encrypted EBS](docs/diagrams/finguard-architecture.png)

The VPC spans two Availability Zones in London. EKS workers ran in public subnets and application traffic stayed private. An authorised VPC client resolved `finguard.local` through Route 53 and connected to an internal Network Load Balancer. NGINX terminated TLS and routed requests to the FinGuard Service. For the laptop demonstration I used the EKS API to forward the ingress Service to `https://finguard.local:8444`.

Argo CD reconciled the FinGuard Helm chart from GitHub. Prometheus scraped the application’s `/metrics` endpoint through a ServiceMonitor and collected Kubernetes and node metrics. Grafana queried Prometheus for its dashboards. The single FinGuard pod stored its SQLite workspace on encrypted gp3 EBS.

[Editable AWS diagram](docs/diagrams/finguard-architecture.drawio) · [Vector diagram](docs/diagrams/finguard-architecture.svg) · [CI/CD and GitOps diagram](docs/diagrams/devsecops-delivery.svg) · [Kubernetes platform diagram](docs/diagrams/kubernetes-platform.svg) · [Architecture guide](docs/ARCHITECTURE.md)

## Application showcase

![FinGuard dashboard with synthetic payment activity and risk distribution on EKS](docs/screenshots/application/eks-homepage.png)

<details>
<summary>Fraud investigation, completed simulation and risk assessment</summary>

![Fraud investigation showing a flagged payment](docs/screenshots/application/eks-fraud-dashboard.png)

![Completed synthetic authorised push payment simulation](docs/screenshots/application/eks-completed-simulation.png)

![Risk assessment showing rule contributions and the linked incident](docs/screenshots/application/eks-risk-assessment.png)

</details>

## Technology stack

| Technology | Role |
| --- | --- |
| Terraform, S3 | Modular AWS and Kubernetes provisioning, versioned remote state and S3 lock files |
| EKS, EC2, VPC, Route 53, EBS | Managed Kubernetes, worker compute, private networking and encrypted workspace storage |
| GitHub Actions, Docker, ECR | CI, image builds and registry |
| Checkov, Trivy, Cosign | Infrastructure and manifest checks, vulnerability scans and image signing |
| Kubernetes, Helm, Argo CD | Workload configuration, add-on installation and GitOps reconciliation |
| NGINX Ingress, cert-manager, ExternalDNS | Request routing, private TLS and DNS records |
| Prometheus, Grafana | Metrics collection and dashboards |
| Python, Flask, Gunicorn, SQLite | Web console, API and workspace database |

## Infrastructure as Code

I split the Terraform into two deployment roots with separate S3 state keys and native S3 lock files. Stage 1 provisioned the VPC, managed EKS workers, ECR and the EBS CSI add-on, alongside IAM roles and EKS access entries. A separate bootstrap root configured GitHub OIDC roles. Stage 2 consumed Stage 1 outputs and installed platform Helm releases and CRDs before planning and applying the remaining Kubernetes resources.

## CI/CD and GitOps

- **Pipeline 1** checked Terraform formatting and validation and ran Checkov on GitHub-hosted Ubuntu. Stage 1 also planned and applied on Ubuntu. Stage 2 bootstrap and apply ran on a self-hosted Windows runner with access to the restricted EKS API. The full applies planned again before applying and rejected deletions and replacements. [Workflow and jobs](docs/screenshots/pipelines/WORKFLOW-RUNS.md)
- **Pipeline 2** ran application tests, Checkov and Trivy filesystem scans. Docker built and pushed a candidate to ECR. Trivy scanned that digest, Cosign signed it and the workflow wrote it to Helm values. Argo CD pulled the change and reconciled the release while the workers pulled the pinned image from ECR. The Windows job checked the Argo CD revision, rollout, running image, health and readiness. [Successful release run](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689)

[![Successful GitHub Actions release showing four completed jobs](docs/screenshots/pipelines/pipeline2-deployment-page.png)](docs/screenshots/pipelines/pipeline2-deployment-success.png)

<details>
<summary>Successful Terraform workflow runs</summary>

[![Stage 1 AWS plan and apply succeeded](docs/screenshots/pipelines/pipeline1-stage1-aws-success.png)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429)

[![Stage 2 Helm and CRD bootstrap succeeded](docs/screenshots/pipelines/pipeline1-stage2-bootstrap-success.png)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759)

[![Stage 2 Kubernetes apply succeeded](docs/screenshots/pipelines/pipeline1-stage2-kubernetes-success.png)](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599)

</details>

![Argo CD resource tree showing FinGuard Synced and Healthy](docs/screenshots/gitops/finguard-resource-tree.png)

## Security

GitHub Actions used OIDC to assume scoped AWS IAM roles with temporary credentials. Platform service accounts used IAM roles for service accounts (IRSA) where configured. The EKS API supported private access and restricted the public endpoint by CIDR. Argo CD authenticated to the private repository with a scoped read-only SSH deploy key.

The chart configured a non-root container, read-only root filesystem, dropped capabilities and default seccomp. I verified that Kubernetes accepted the NetworkPolicy. Enforcement by the deployed CNI remained unverified. cert-manager issued the HTTPS certificate through a private CA. I validated it during the EKS demo. Cosign signing ran in CI. Cluster-side signature enforcement was outside the implementation.

## Observability

Prometheus discovered FinGuard through a ServiceMonitor and collected HTTP request rates, latency, Kubernetes object state and node and pod resource metrics. Grafana displayed those series. The balance and transaction gauges describe synthetic fixtures.

![Grafana showing FinGuard request rates, latency and pod resources](docs/screenshots/monitoring/grafana/finguard-app.png)

<details>
<summary>Prometheus scrape targets</summary>

![Prometheus showing the FinGuard ServiceMonitor target up](docs/screenshots/monitoring/prometheus/targets.png)

</details>

[Monitoring captures and verification](docs/screenshots/INDEX.md#monitoring)

## Engineering challenges and solutions

| Problem | Diagnosis and resolution |
| --- | --- |
| Terraform proposed recreating resources already on EKS | An interrupted apply left resources missing from state. I checked that the lock had no active owner, recovered the lock and imported the surviving objects. The next full plan reported no changes. |
| Stage 2 and deployment verification failed on Windows | The runner selected WSL Bash for Windows paths. I selected Git for Windows Bash and disabled path conversion for the Kubernetes API request that needed its original path. |
| Argo CD failed to sync the private repository | I checked the repository URL and chart path, configured a repository-scoped read-only deploy key, then verified the application was Synced and Healthy. |
| Stage 2 tried to create resources before their dependencies were ready | I added namespace dependencies and separated Helm and CRD bootstrap from the full plan and apply. |

[Historical troubleshooting and recovery](docs/ASSESSMENT.md#troubleshooting-and-recovery)

## Running locally

From the repository root on Windows, run the launcher with Python 3.12 or later installed. It sets up the virtual environment, starts FinGuard on `http://localhost:8080` and opens your browser. Register a demo workspace to save simulations and investigation decisions. The launcher stores its SQLite database under `.finguard/`.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\start-finguard.ps1
```

## Deployment guide

The guide covers AWS and GitHub bootstrap, the staged Terraform workflows, Argo CD repository access, verification and teardown. The EKS captures in this repository are historical. [Deployment guide](docs/DEPLOYMENT.md)

## Repository structure

```text
.github/    Workflows and Stage 2 input generation
app/        Flask app, tests and Dockerfile
infra/      Terraform bootstrap roots, stages and modules
deploy/     FinGuard Helm chart and Argo CD configuration
k8s/base/   Earlier Kubernetes manifests
scripts/    Local launcher and EKS access helper
docs/       Architecture, deployment guide and evidence
```

## Design decisions and limitations

- I kept the EKS demo private so access was limited to authorised VPC clients or operators using an EKS port forward. HTTPS used a private development CA that clients had to trust.
- SQLite kept the demo self-contained. One application replica used one encrypted gp3 EBS volume through a `ReadWriteOncePod` claim. The `Recreate` rollout briefly interrupted service. I verified workspace persistence across browser reloads. Recovery after pod replacement remains untested.
- Development monitoring used ephemeral storage. Application data represents fictional accounts and payments. The cloud infrastructure was temporary.

## Author

Faizan Akbar
