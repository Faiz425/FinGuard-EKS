# Project Board

Use this backlog as the initial board. Create corresponding issues/cards in GitHub Projects once the remote repository is available. Keep each item small, link pull requests to it, and attach verification evidence before marking it done.

**Total rubric points: 135**  
**Status key:** ⬜ Not started · 🟨 In progress · ✅ Done

## 1. Board / Tickets — 10 points

- ⬜ Create a GitHub repository and project board for this assignment.
  - Acceptance: the board tracks all nine rubric categories; work is divided into reviewable tasks and linked to pull requests.
- ⬜ Record project decisions: AWS region, domain, account/budget limits, and deployment environment.
  - Acceptance: decisions and prerequisites are documented; no credentials are committed.

## 2. Terraform for AWS Infrastructure — 15 points

- ⬜ Implement reusable Terraform modules for VPC, EKS, and required AWS resources.
  - Acceptance: EKS worker nodes use private subnets; load balancer subnets are public; IAM and security groups follow least privilege.
- ⬜ Configure secure remote Terraform state and document initialization.
  - Acceptance: state is remotely stored, encrypted, versioned, and locked; Terraform plan/validation is reproducible.

## 3. NGINX Ingress Controller — 10 points

- ⬜ Install NGINX Ingress Controller and route traffic to the sample application.
  - Acceptance: the ingress has a healthy external endpoint and routes requests to the intended Kubernetes service.

## 4. CertManager & ExternalDNS — 20 points

- ⬜ Configure ExternalDNS with narrowly scoped Route 53 permissions.
  - Acceptance: the application hostname is created/updated from ingress configuration, with ownership protection enabled.
- ⬜ Configure CertManager and Let’s Encrypt TLS.
  - Acceptance: certificate issuance and renewal work; HTTPS is valid and HTTP redirects to HTTPS.

## 5. Monitoring Setup — 15 points

- ⬜ Install Prometheus and Grafana and configure cluster/application metrics.
  - Acceptance: dashboards show CPU, memory, pod health, node status, and ingress traffic; evidence is documented.

## 6. Pipeline 1: Terraform — 10 points

- ⬜ Add a Terraform GitHub Actions workflow.
  - Acceptance: pull requests run formatting, validation, security checks, and plan; apply is gated and uses short-lived AWS credentials.

## 7. Pipeline 2: Security, Docker — 30 points

- ⬜ Add Terraform security scanning with Checkov.
  - Acceptance: CI reports findings and blocks or documents policy exceptions.
- ⬜ Build, scan, and publish a versioned application image.
  - Acceptance: CI runs tests and Trivy, then pushes an immutable image tag/digest to ECR only when checks pass.
- ⬜ Deploy changes through the GitOps flow.
  - Acceptance: CI updates the desired image version in Git; ArgoCD deploys it without direct pipeline `kubectl` deployment.

## 8. ArgoCD (GitOps) — 15 points

- ⬜ Install ArgoCD and connect it to the desired-state repository.
  - Acceptance: a Git change is reconciled to the cluster; app health and sync status are visible.

## 9. Architecture Design — 10 points

- ⬜ Document the architecture and operational workflow.
  - Acceptance: the diagram shows AWS networking, EKS, IAM/security boundaries, ingress traffic, DNS, TLS, CI/CD, ArgoCD, Prometheus, and Grafana.

## Completion evidence

- ⬜ README includes prerequisites, setup/deploy/cleanup steps, verification commands, and cost notes.
- ⬜ Screenshots or command output demonstrate HTTPS, ArgoCD sync, security scans, and monitoring dashboards.
- ⬜ Teardown is verified and no unneeded billable resources remain.
