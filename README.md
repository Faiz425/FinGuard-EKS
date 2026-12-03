# FinGuard — Cloud-Native Banking Cyber Defence & Fraud Intelligence Platform

FinGuard demonstrates how to provision, deliver and operate a banking security workload on Amazon EKS. The platform uses staged Terraform, a scanned and signed container release, Argo CD reconciliation, and Prometheus and Grafana monitoring. The browser console gives analysts a synthetic workspace for payment review and incident investigation.

**Project status.** The rebuilt FinGuard environment was verified on Amazon EKS in London on 3 December 2026. The single application pod used a bound, encrypted EBS volume for SQLite. The temporary deployment is awaiting teardown approval. The console also runs locally at [localhost:8080](http://localhost:8080).

[Run locally](#run-locally-on-windows) · [Application showcase](#application-showcase) · [Architecture](#architecture) · [Delivery and evidence](#delivery-and-evidence) · [Assessment mapping](docs/ASSESSMENT.md)

## The engineering problem

Fraud analysts need to see why a payment was flagged, compare related activity and preserve the evidence behind a decision. Platform operators need a repeatable way to release the workload, trace what ran and investigate failures across the app and cluster. FinGuard joins those two sets of work in a single demonstration. Its payments, identities, threat observations and business outcomes are synthetic. The UK Finance fraud report and the FCA's operational resilience material provide the business context. [UK Finance](https://www.ukfinance.org.uk/policy-and-guidance/reports/annual-fraud-report-2025) · [FCA](https://www.fca.org.uk/firms/operational-resilience)

## Application showcase

![FinGuard overview on Amazon EKS showing synthetic payments, risk distribution and security activity](docs/screenshots/application/eks-homepage.png)

The EKS demo generated a fictional payment and linked incident, then recovered the saved simulation after a reload. [Completed simulation](docs/screenshots/application/eks-completed-simulation-browser.png) · [Payment risk assessment](docs/screenshots/application/eks-risk-assessment.png)

| Workflow | What the console supports |
| --- | --- |
| Fraud intelligence and transaction investigation | Filter and search synthetic payments, inspect rule weights and evidence, and record a simulated decision. Same-account telemetry helps explain some account takeover findings. |
| Threat detection and incident response | Review generated observations and severities, open linked evidence, assign a case, record notes and advance through permitted status transitions. |
| Simulation Lab and security analytics | Run scenarios such as account takeover, authorised push payment fraud and ransomware telemetry. Inspect the resulting run history, case and transaction links, and trend and risk summaries. |
| Identity and workspace management | Create a demo analyst account, sign in, return to saved work and view an audit trail. An administrator provisioned through the local CLI can revoke analyst sessions. |

<details>
<summary>Open the local application screenshots</summary>

![FinGuard Security Overview with local synthetic findings, risk distribution and trends](docs/screenshots/finguard-overview.png)

### Fraud intelligence

![Fraud Intelligence table with synthetic scores and severity filters](docs/screenshots/fraud-intelligence.png)

### Transaction investigation

![Transaction details with contributing risk rules and a simulated decision control](docs/screenshots/transaction-investigation.png)

### Threat detection

![Threat Detection view of generated events, severities and affected services](docs/screenshots/threat-detection.png)

### Incident response

![Incident case with linked evidence, assignment and status controls](docs/screenshots/incident-response.png)

### Simulation Lab

![Simulation Lab scenario library and local run history](docs/screenshots/simulation-lab.png)

### Security analytics

![Security analytics showing trends and frequencies for synthetic findings](docs/screenshots/security-analytics.png)

### Authentication and workspace management

![Account creation dialog before a passphrase is entered](docs/screenshots/workspace-registration.png)

![Signed-in workspace settings with the demo analyst identity](docs/screenshots/workspace-management.png)

</details>

## Architecture

![FinGuard AWS topology showing the London region, two Availability Zones, public workers and private ingress](docs/diagrams/aws-infrastructure.png)

Stage 1 provisions the VPC, EKS 1.32, a managed EC2 node group, ECR, IAM and the EBS CSI add-on. The VPC has one public and one private subnet in each of two Availability Zones. The worker group uses the public subnets for outbound registry access. Private networking includes an S3 gateway endpoint and interface endpoints for ECR API and Docker Registry, CloudWatch Logs and EC2. The development design disables NAT gateways. EKS has a private API endpoint and a CIDR-restricted public endpoint.

Stage 2 connects to the Stage 1 cluster and installs NGINX Ingress, cert-manager, ExternalDNS, Argo CD and kube-prometheus-stack. Traffic from a VPC client resolves through a private Route 53 zone to an internal Network Load Balancer. NGINX terminates TLS using a certificate issued by the private development CA and routes to the FinGuard ClusterIP Service. The chart, Terraform module sources, network ranges, and cluster and workload identities are documented in the [architecture guide](docs/ARCHITECTURE.md).

<details>
<summary>Open the delivery and application diagrams</summary>

![Two GitHub Actions pipelines with separate infrastructure and application delivery stages](docs/diagrams/devsecops-delivery.png)

![Flask application, workspace authorisation, scoring and incident rules, SQLite and metrics](docs/diagrams/application-architecture.png)

</details>

| Area | Technology and design choice |
| --- | --- |
| Infrastructure | Terraform modules and two root states on encrypted, versioned S3 with native lock files. Separate states allow the AWS and Kubernetes layers to converge on different schedules. |
| Containers and orchestration | Docker, ECR, EKS and Helm demonstrate image promotion into a managed Kubernetes cluster with repeatable manifests. |
| Delivery and GitOps | GitHub Actions uses OIDC for temporary AWS credentials. Argo CD reconciles the application from the scanned image digest recorded in Git. |
| Security | Checkov checks infrastructure and rendered Kubernetes manifests. Trivy scans the workspace and candidate image. Cosign signs the exact scanned digest. |
| Networking | VPC routes and security groups, NGINX Ingress, an internal NLB, cert-manager, ExternalDNS and Route 53 keep app traffic within the development network. |
| Observability | Prometheus collects workload and infrastructure metrics. Grafana visualises the cluster, nodes, pods, namespaces and application. |
| App and persistence | Python, Flask and Gunicorn serve the console and APIs. SQLite provides local accounts, sessions, synthetic records and audits. The latest chart maps that database to a single encrypted EBS volume. |

## Delivery and evidence

**Pipeline 1 — Terraform.** Formatting and validation run alongside Checkov. A manually selected Stage 1 plan or apply runs on an Ubuntu runner. The Stage 2 bootstrap, plan and apply use the self-hosted Windows runner to reach the allowlisted EKS API. Stage 2 also reads Stage 1 outputs to configure Kubernetes and Helm. The guarded apply paths use fresh plans and reject deletions and replacements. See the [workflow](.github/workflows/pipeline1-terraform.yaml), [successful Stage 1 plan and apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46989418358), [successful Stage 2 apply](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46992253971) and [final Stage 2 plan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46993250243).

**Pipeline 2 — Application release.** Checkov scans the Terraform and Helm render, and Trivy scans the working tree. The build job pushes a candidate to ECR, scans the candidate by digest and uses keyless Cosign signing. A failed scan blocks promotion. The GitOps job records the digest in the chart values, and Argo CD reconciles from the private GitHub repository. The self-hosted Windows job checks Argo CD sync and health, the deployed digest, the rollout and service health. Pull requests can exercise the checks without promoting an image. See the [workflow](.github/workflows/pipeline2-security-docker-k8s.yaml) and [successful upgraded console release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798).

The 3 December environment passed Stage 2 bootstrap, Stage 2 apply and a full application release. The current Stage 1 CI apply attempt failed. The earlier successful Stage 1 run demonstrates the pipeline's apply path, and current AWS and Kubernetes output confirms the rebuilt infrastructure. See the [GitHub job record](docs/screenshots/pipelines/WORKFLOW-RUNS.md), [evidence index](docs/screenshots/INDEX.md) and [assessment guide](docs/ASSESSMENT.md).

## Security and observability

- **Identity and access.** The workflows assume separate AWS roles through GitHub OIDC. EKS access entries and Kubernetes permissions scope the deployment verifier. Platform service accounts use IRSA where configured. The FinGuard pod disables service account token automount.
- **Release and runtime.** The container runs as a non-root UID with a read-only root filesystem, default seccomp and dropped Linux capabilities. The chart uses a digest, declares a NetworkPolicy and mounts writable storage only for runtime and workspace data. Signing is recorded in the workflow. Cluster-side signature admission is a separate control that this project does not implement.
- **Application and secrets.** The console uses scrypt passphrase hashes, expiring opaque sessions, SameSite/HttpOnly cookies, CSRF checks on workspace mutations and server-side role and ownership checks. The GitHub environment supplies deployment secrets, and Kubernetes Secrets hold the repository deploy key and certificates. The [repository audit](docs/REPOSITORY-HYGIENE.md) records local and tracked artefacts that need review before sharing.
- **Metrics.** Prometheus uses the app's ServiceMonitor and scrapes `/metrics` for request counters and latency plus the legacy fixture gauges. Node exporter, kube-state-metrics and kubelet series provide CPU, memory, node, pod and namespace signals. Grafana provisions five dashboards. Liveness uses `/health`. Readiness checks the SQLite workspace via `/ready`. The current application target was up, and live Prometheus queries returned application, HTTP request rate, node CPU and node memory series. [Live verification](docs/screenshots/infrastructure/live-application-and-monitoring.txt)

![Grafana showing live FinGuard request rate, latency and pod CPU and memory](docs/screenshots/monitoring/grafana/finguard-app.png)

## Run locally on Windows

Use Python 3.12 or later, Windows PowerShell and a modern browser. The launcher works from any directory when invoked by its full path. It reuses `.venv`, installs the pinned dependencies when required and creates the SQLite schema on first use. First-time dependency installation requires access to a Python package index.

```powershell
.\scripts\start-finguard.ps1
```

If Windows blocks local scripts, use a process-scoped execution policy. The same command also works from Git Bash, with the path form shown below.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\start-finguard.ps1
```

```bash
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File ./scripts/start-finguard.ps1
```

1. Open [http://localhost:8080](http://localhost:8080). Use **Sign in → Create analyst workspace** and a demo-only passphrase of at least 12 characters.
2. In **Simulation Lab**, run **Account Takeover**. In **Transactions**, open the flagged payment to inspect the rule weights and related observations. In **Incidents**, open the linked case and record a simulated decision or case update.
3. Return to **Settings** to inspect the workspace identity or sign out. Press **Ctrl+C** in the launcher terminal to stop the local service.

The launcher stores data in `.finguard/workspace.sqlite3` and reuses the existing file across restarts. Set `FINGUARD_DB` to an existing database path before starting if your workspace already lives elsewhere. Use `-NoBrowser` to keep the browser closed. The earlier `8082` preview kept `8080` available for the EKS port-forward helper. The standalone launcher now uses `8080`. If another service owns that port, the launcher reports its process and PID. Close it using its own shutdown procedure before retrying. The [EKS port-forward helper](scripts/access-finguard.ps1) is for a deployed environment.

## Testing

```powershell
.\.venv\Scripts\python.exe -B -m unittest discover -s app -v
helm lint deploy/helm/finguard
helm template finguard deploy/helm/finguard --namespace finguard
```

The app suite checks the public APIs, health, readiness, Prometheus exposition, authentication, session revocation, workspace isolation, fraud scoring, threat rules and case and simulation flows. The browser smoke test covers account creation, filtering, transaction and incident detail views, simulation results and mobile navigation. The local restart check uses a disposable database to verify that a saved workspace survives a restart. See the [verification record](docs/ASSESSMENT.md#portfolio-verification) for results.

## Future cloud redeployment

This project was deployed in `eu-west-2`. To reproduce it, review the pinned EKS and chart versions, the versioned state backend, IAM/OIDC bootstrap and the GitHub development environment settings. Allowlist the operator and Windows runner egress CIDRs for EKS. Run the existing Stage 1 plan and apply, then Stage 2 bootstrap for the CRDs and a full Stage 2 plan and apply. Confirm the add-ons and private DNS before invoking Pipeline 2. Verify EBS claim binding, database readiness and, when a pod replacement is authorised, workspace recovery. When retiring the environment, remove Stage 2 before Stage 1 and explicitly account for the retained EBS volume and remote state. [Architecture guide](docs/ARCHITECTURE.md)

## Decisions and limitations

- **EKS and GitOps.** A managed control plane leaves node, networking, identity, release and workload operations visible for assessment. Argo CD gives a reviewable desired state and a way to detect drift. Network reachability and AWS and Kubernetes authorisation remain separate checks.
- **Staged Terraform.** The split gives Kubernetes and Helm providers an existing endpoint, CA and running cluster. Bootstrap addresses CRD discovery before Terraform tries to manage custom resources. The Stage 2 recovery showed the value of S3 versioning, explicit locking and a fresh convergence plan.
- **Private DNS and monitoring.** The private hosted zone supports VPC-only application access while the public API endpoint remains CIDR-restricted for operations. Platform dashboards exposed missing data sources and joins during verification. Development Prometheus and Grafana used ephemeral storage.
- **SQLite and simulated analytics.** SQLite keeps the local demo self-contained. One app pod can mount the new volume, and a replacement interrupts service. An EBS volume is tied to an Availability Zone. Detection uses explainable rules without machine learning. This demonstration has no live payment processing, MFA, external identity provider, distributed database or signature admission policy.
- **Cost and recovery.** The temporary footprint includes EKS, two EC2 workers, interface endpoints, an internal NLB and an encrypted workspace volume with a `Retain` reclaim policy. The teardown requires approval after evidence review. The troubleshooting record covers intermittent Windows EKS API connectivity, Git Bash selection on the self-hosted runner and Helm release recovery. [Troubleshooting record](docs/ASSESSMENT.md#troubleshooting-and-recovery)

## Repository layout

```text
app/                         Flask application, tests, dependencies and Dockerfile
infra/                       Terraform bootstrap, staged environments and modules
deploy/                      FinGuard Helm chart and Argo CD definitions
k8s/base/                    Earlier Kubernetes manifests retained for reference
.github/workflows/           Terraform and application delivery workflows
.github/scripts/             CI helper for Stage 2 Terraform inputs
scripts/                     Standalone local launcher and EKS access helper
docs/                        Architecture, assessment evidence and hygiene audit
docs/diagrams/               Editable Draw.io diagrams and SVG/PNG exports
docs/screenshots/            Local and EKS browser captures, AWS output and CI evidence
PROJECT_BOARD.md             Criteria, acceptance checks and evidence links
```

## CV summary

Built and verified an Amazon EKS DevSecOps platform for a synthetic banking security workload. Provisioned the infrastructure with staged Terraform and S3-backed state, delivered digest-pinned images through OIDC-authenticated GitHub Actions and Argo CD, and implemented Checkov, Trivy, Cosign, private TLS ingress and Prometheus/Grafana monitoring.

## Author

Faizan Akbar
