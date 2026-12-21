# FinGuard on Amazon EKS

FinGuard is a synthetic banking fraud and incident-response console. The app lets analysts investigate payments, run simulated incidents and save isolated workspaces. The platform demonstrates how to deploy and operate a stateful application with Terraform, Kubernetes, GitOps and automated security checks.

The original **NGINX-based deployment ran on AWS** and was decommissioned after evidence capture. The **Envoy Gateway migration was tested in kind**. The AWS diagrams describe the configuration on this branch. [Original deployment evidence](docs/screenshots/INDEX.md) · [Migration validation](docs/VALIDATION.md)

## AWS architecture

[![Animated FinGuard architecture showing the internal NLB, Envoy Gateway, FinGuard, GitOps, monitoring and storage](docs/diagrams/finguard-architecture.gif)](docs/diagrams/finguard-architecture.png)

Terraform Stage 1 provisions the VPC, EKS managed control plane and private worker nodes, IAM and ECR. Stage 2 installs the platform charts and configures DNS, routing and the Argo CD Application. The two stages use separate S3 state files and locks.

A VPC client resolves one of four names in the private `finguard.local` zone and reaches the internal NLB. Envoy terminates TLS using certificates issued by cert-manager, redirects HTTP to HTTPS and routes to FinGuard, Argo CD, Prometheus or Grafana. The AWS Load Balancer Controller manages the NLB from Envoy’s Service. ExternalDNS publishes addresses from the Gateway. [Architecture details](docs/ARCHITECTURE.md) · [Editable animated layout](docs/diagrams/finguard-architecture.drawio) · [Detailed AWS diagram](docs/diagrams/finguard-aws-envoy.png)

## CI/CD and GitOps

![FinGuard delivery workflow from GitHub Actions through ECR and Argo CD to EKS](docs/diagrams/finguard-cicd-gitops.png)

GitHub Actions runs the Python regression suite, renders and checks Helm manifests, builds the container, and scans it with Trivy. An explicitly authorised `publish` dispatch on `main` uses the `dev` environment to publish, sign and pin the scanned image digest. An operator reviews the GitOps commit and manually syncs that revision in Argo CD. A separate read-only `verify` dispatch checks the approved revision, deployed image, readiness and route conditions. Terraform CI validates with the remote backend disabled. Cloud operations require manual dispatch and an authorization input that defaults to off. [Editable diagram](docs/diagrams/finguard-cicd-gitops.drawio)

## Stack and engineering decisions

| Area | Configuration |
| --- | --- |
| Application | Python 3.12, Flask, Gunicorn and SQLite. One pod with a `Recreate` deployment, health and database readiness probes, resource bounds and a graceful shutdown window. |
| Infrastructure | Terraform, EKS 1.36, AL2023 workers in private subnets, internal NLB, private Route 53, private ECR and encrypted gp3 EBS. One zonal NAT gateway provides the platform’s outbound access. |
| Gateway | Envoy Gateway 1.10.1 and Gateway API resources at `gateway.networking.k8s.io/v1`. Dedicated HTTPS listeners restrict which namespaces can attach routes. |
| Security | Restricted FinGuard namespace, non-root container with a read-only root filesystem, VPC CNI NetworkPolicy, workload IAM roles, OIDC for CI and a private CA. Grafana uses a Kubernetes Secret supplied by the operator. |
| Observability | Prometheus and Grafana. The FinGuard dashboard is joined by a Gateway dashboard for traffic rate, 5xx responses, p95 latency and scrape health. |

The switch from retired community ingress-nginx to Gateway API gives the shared entry point and the application route separate owners. Terraform owns the Gateway and platform routes. Argo CD owns the FinGuard HTTPRoute and backend. [Kubernetes retirement notice](https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/)

## Run and verify locally

Use Docker with Linux containers, kind, Helm, kubectl, Python 3.12+ and Bash. The script sets up a named local cluster, builds FinGuard, installs the platform and runs the smoke test.

```bash
bash scripts/deploy-kind.sh
```

The test checks Gateway and route status, private CA trust, redirects and the four backends. It also restarts the FinGuard pod and checks that a synthetic workspace survives, then queries Prometheus for Envoy metrics. For the console alone, Windows users can run `./scripts/start-finguard.ps1`. [Local validation and cleanup](docs/VALIDATION.md)

[![FinGuard console showing synthetic transactions and fraud risk indicators](docs/screenshots/finguard-overview.png)](docs/screenshots/INDEX.md)

## Deploy and tear down on AWS

Use the [deployment runbook](docs/DEPLOYMENT.md) for backend and OIDC bootstrap, Stage 1, Stage 2 CRD bootstrap, Grafana Secret setup, the first image release and service verification. Teardown removes the Gateway while the AWS and Envoy controllers can clean up its NLB, then removes Stage 2 before Stage 1. The retained workspace volume requires an explicit retention or deletion decision.

## Limits and next steps

- The SQLite workspace is single-writer and tied to one EBS availability zone. Releases may briefly interrupt requests. Test snapshot and restore before using data you need to keep.
- One NAT gateway limits outbound availability to its AZ. Monitoring history is ephemeral and Prometheus is restricted by the private network boundary. VPC clients need a trusted CA and access to the private DNS zone.
- The next AWS verification should check the NLB and targets, Route 53 records, IRSA and GitHub OIDC, CNI policy enforcement and the EBS attachment and encryption. [AWS verification checklist](docs/DEPLOYMENT.md#verify-on-aws)

## Original AWS evidence

The captures show the original NGINX-based deployment. [Evidence index](docs/screenshots/INDEX.md) · [Original AWS architecture](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.gif) · [Original workflow runs](docs/screenshots/pipelines/WORKFLOW-RUNS.md)
