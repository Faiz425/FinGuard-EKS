# FinGuard EKS Platform

FinGuard is a financial risk and fraud simulation application I deployed on Amazon EKS. I built it to get hands-on experience provisioning Kubernetes with Terraform, releasing containers through CI/CD and GitOps, and operating a private workload with monitoring and TLS.

## Application

Analysts can search synthetic payments, inspect the rules behind a risk score and investigate linked incidents. A private demo workspace saves decisions, audit records and simulation history in SQLite. I ran an authorised push payment fraud scenario on EKS and confirmed that the same workspace and result were available after a browser reload.

![FinGuard dashboard with synthetic payment activity and risk distribution](docs/screenshots/application/eks-homepage-browser.png)

![FinGuard Simulation Lab showing a completed synthetic payment fraud scenario](docs/screenshots/application/eks-completed-simulation-browser.png)

## Architecture

![FinGuard AWS architecture showing the VPC, public EKS workers, private NLB and regional AWS services](docs/diagrams/finguard-architecture.png)

The VPC spans two Availability Zones in London (`eu-west-2`). EKS workers run in public subnets. The application is private. A VPC client resolves `finguard.local` through Route 53, then connects to the internal Network Load Balancer. NGINX terminates TLS and routes to the FinGuard Service. For demonstrations from my laptop, I forward the ingress Service over the EKS API and map the hostname to loopback. [Architecture and traffic paths](docs/ARCHITECTURE.md)

![AWS CLI and Kubernetes output showing an active EKS cluster and two Ready workers](docs/screenshots/infrastructure/eks-cluster-and-nodes.png)

## Technology stack

| Technology | Role |
| --- | --- |
| EKS, EC2, VPC, Route 53 | Managed Kubernetes, worker compute and private application networking |
| ECR, EBS, S3, IAM and KMS | Image registry, workspace volume, remote Terraform state, AWS identity and encryption |
| Terraform, Kubernetes and Helm | Stage the cloud infrastructure, platform add-ons and workload configuration |
| GitHub Actions, Docker and Argo CD | Test and build the release, update Git and reconcile the Helm deployment |
| Checkov, Trivy and Cosign | Check infrastructure and manifests, scan the candidate image and sign its digest |
| NGINX Ingress, cert-manager and ExternalDNS | Route traffic, issue private certificates and manage DNS records |
| Prometheus and Grafana | Scrape metrics and display cluster and application dashboards |
| Python, Flask, Gunicorn and SQLite | Serve the console and APIs and persist private demo workspaces |

## Infrastructure

I bootstrap the versioned S3 backend and the GitHub OIDC roles first. Stage 1 creates the AWS network, EKS, ECR, IAM and EBS CSI add-on. Stage 2 uses Stage 1 outputs and the live EKS endpoint to configure the Kubernetes and Helm providers. It installs Helm releases and CRDs before planning their custom resources. The stages have separate state keys and S3 lock files. The main apply jobs use fresh plans and reject changes that include deletions or replacements. [Cloud deployment guide](docs/DEPLOYMENT.md)

## CI/CD and GitOps

- **Pipeline 1** runs Terraform formatting, validation and Checkov. Stage 1 plan and apply run on GitHub-hosted Ubuntu. Stage 2 bootstrap and apply use a self-hosted Windows runner with EKS API access. [Stage 1](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) · [Stage 2 bootstrap](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47143746759) · [Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47147805599)
- **Pipeline 2** tests Flask, scans Terraform and the rendered chart with Checkov, and scans the source with Trivy. It builds and pushes a candidate to ECR, scans it by digest, signs it with keyless Cosign and updates the Helm image digest in Git. Argo CD reads the private repository and reconciles the chart. The Windows job checks sync, rollout, image digest, health and readiness. [Successful release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) · [GitHub job evidence](docs/screenshots/pipelines/WORKFLOW-RUNS.md)

![Argo CD resource tree showing FinGuard Synced and Healthy on EKS](docs/screenshots/gitops/finguard-resource-tree-browser.png)

## Security

GitHub Actions assumes scoped AWS IAM roles through OIDC. Platform service accounts use IRSA where configured, and Argo CD pulls through a repository-scoped read-only SSH deploy key. The EKS public API is CIDR-restricted. The workload runs as non-root with a read-only root filesystem, dropped capabilities and default seccomp. I verified that Kubernetes accepted the NetworkPolicy. Traffic enforcement was unverified on the deployed VPC CNI configuration. Application access uses passphrase hashing, expiring sessions, CSRF checks and server-side workspace authorisation. Cosign signs releases in CI. Cluster admission does not enforce those signatures.

## Monitoring

Prometheus scrapes FinGuard through a ServiceMonitor and collects Kubernetes and node metrics. Grafana shows request rate and latency, pod resources and cluster utilisation. The balance and transaction gauges report synthetic fixtures. [Monitoring and deployment evidence](docs/screenshots/INDEX.md)

![Grafana showing FinGuard request traffic, latency and pod resource usage](docs/screenshots/monitoring/grafana/finguard-app.png)

![Prometheus targets showing the FinGuard ServiceMonitor target up](docs/screenshots/monitoring/prometheus/targets-browser.png)

## Engineering challenges

- An interrupted Terraform apply left objects on EKS that were missing from remote state. I checked the lock owner, imported the live objects and verified that a new plan converged.
- Stage 2 received Windows paths in a WSL Bash shell. I traced the runner shell selection and used Git for Windows Bash. I also set `MSYS_NO_PATHCONV=1` for the verification request so Git Bash would preserve the Kubernetes API path.
- The private repository initially failed to sync in Argo CD. I checked the repository URL and chart path, configured a read-only deploy key and verified sync and health. [Troubleshooting notes](docs/TROUBLESHOOTING.md)

## Running locally

On Windows, use Python 3.12 or later and PowerShell. The launcher creates or reuses a local virtual environment and opens the console on `http://localhost:8080`. This runs a separate local demo database.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\start-finguard.ps1
.\.venv\Scripts\python.exe -B -m unittest discover -s app -v
```

## Repository structure

```text
app/                Flask app, tests and Dockerfile
infra/              Terraform roots, bootstrap and modules
deploy/             FinGuard Helm chart and Argo CD manifests
.github/workflows/  Infrastructure and application pipelines
scripts/            Local launcher and EKS access helper
docs/               Architecture, deployment guide and evidence
```

## Design decisions and limitations

The development cluster is active pending teardown. The temporary design uses private application access and a private CA. SQLite runs on encrypted gp3 EBS with a single `ReadWriteOncePod` claim, so a `Recreate` rollout briefly interrupts service. Development monitoring uses ephemeral storage. All payment data and security scenarios are synthetic. [Verification and assessment](docs/ASSESSMENT.md)

## Author

Faizan Akbar
