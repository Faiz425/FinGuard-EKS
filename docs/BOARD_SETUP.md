# GitHub Projects Board Setup

> Historical record of the original NGINX-based project. The Envoy Gateway migration is documented in the current project README.

This document describes the ticketing system setup for the FinGuard-EKS project using **GitHub Projects (beta)**.

## Project Board

**Board URL**: `https://github.com/users/Faiz425/projects/` (or `https://github.com/Faiz425/FinGuard-EKS/projects`)

## Columns (Status Workflow)

| Column | Description | Automation |
|--------|-------------|------------|
| **Backlog** | New issues, ideas, future work | Manual triage |
| **Ready** | Prioritized, well-defined, ready for work | `labeled: "ready"` |
| **In Progress** | Actively being worked on | `assigned` + `labeled: "in-progress"` |
| **In Review** | PR opened, awaiting review | `PR opened` |
| **Done** | Merged to main, deployed | `PR merged` + `labeled: "done"` |

## Issue Templates

### 1. Feature Request
```markdown
---
name: Feature Request
about: Propose a new feature or enhancement
labels: [feature, needs-triage]
---

## Problem Statement
What problem does this solve?

## Proposed Solution
Describe the solution you'd like.

## Acceptance Criteria
- [ ] Criterion 1
- [ ] Criterion 2

## Dependencies
- None / Links to other issues
```

### 2. Bug Report
```markdown
---
name: Bug Report
about: Report a bug or unexpected behavior
labels: [bug, needs-triage]
---

## Description
Clear description of the bug.

## Steps to Reproduce
1. Step 1
2. Step 2
3. ...

## Expected vs Actual
- Expected: 
- Actual:

## Environment
- Pipeline: Pipeline 1 / Pipeline 2 / Local
- Component: Terraform / Helm / Docker / ArgoCD

## Screenshots/Logs
```

### 3. Infrastructure Task
```markdown
---
name: Infrastructure Task
about: Terraform, AWS, or Kubernetes infrastructure work
labels: [infra, terraform]
---

## Component
- VPC / EKS / IAM / ECR / Monitoring / Networking / Security

## Description
What needs to be done?

## Terraform Files Affected
- `infra/modules/...`
- `infra/envs/dev/stage1-aws/...`
- `infra/envs/dev/stage2-k8s/...`

## Validation Required
- [ ] `terraform fmt -check`
- [ ] `terraform validate`
- [ ] Checkov scan passes
- [ ] Plan reviewed
```

### 4. Pipeline/CI Task
```markdown
---
name: Pipeline/CI Task
about: GitHub Actions workflow changes
labels: [ci, pipeline]
---

## Pipeline
- Pipeline 1 (Terraform) / Pipeline 2 (Security/Docker/K8s)

## Job/Step Affected
- tf-format-validate / tf-security-scan / tf-plan-stage1 / etc.
- security-scans / docker-build-push / gitops-update / post-deploy

## Description
What needs to change?

## Testing
- [ ] YAML syntax valid
- [ ] Workflow runs successfully
- [ ] No masked failures
```

## Labels

| Category | Labels |
|----------|--------|
| **Type** | `feature`, `bug`, `infra`, `ci`, `docs`, `security`, `refactor` |
| **Priority** | `P0-critical`, `P1-high`, `P2-medium`, `P3-low` |
| **Status** | `needs-triage`, `ready`, `in-progress`, `blocked`, `needs-review`, `done` |
| **Component** | `terraform`, `helm`, `docker`, `argocd`, `monitoring`, `networking`, `security`, `iam`, `vpc`, `eks`, `ecr` |
| **Stage** | `stage1-aws`, `stage2-k8s`, `bootstrap` |

## Milestones

| Milestone | Description | Target |
|-----------|-------------|--------|
| **M1: Foundation** | Bootstrap, VPC, EKS, IAM, ECR | Week 1 |
| **M2: Platform** | NGINX, Cert-Manager, ExternalDNS, ArgoCD, Monitoring | Week 2 |
| **M3: Application** | FinGuard Helm chart, HPA, ServiceMonitor, NetworkPolicy | Week 2 |
| **M4: Pipelines** | Pipeline 1 (Terraform CI/CD), Pipeline 2 (Build/Deploy) | Week 3 |
| **M5: Security** | Checkov, Trivy, Cosign, OIDC hardening, IRSA | Week 3 |
| **M6: Polish** | Dashboards, docs, diagrams, cost optimization | Week 4 |

## Automation Rules (GitHub Projects)

1. **Issue → Ready**: When labeled `ready` and all acceptance criteria checkboxes present
2. **Ready → In Progress**: When assigned to user and labeled `in-progress`
3. **In Progress → In Review**: When PR opened linking the issue (`Closes #123`)
4. **In Review → Done**: When PR merged to main
4. **Any → Blocked**: When labeled `blocked` (requires comment with reason)

## Current Active Issues (Example)

| # | Title | Type | Priority | Status | Assignee | Milestone |
|---|-------|------|----------|--------|----------|-----------|
| 1 | Bootstrap S3 + DynamoDB + OIDC | infra | P0 | Done | - | M1 |
| 2 | VPC Module (3 private, 2 public, no NAT) | infra | P0 | Done | - | M1 |
| 3 | EKS Module v1.31 + IRSA | infra | P0 | Done | - | M1 |
| 4 | ECR Repositories + Lifecycle | infra | P1 | Done | - | M1 |
| 5 | NGINX Ingress NodePort | infra | P0 | Done | - | M2 |
| 6 | Cert-Manager Self-Signed CA | infra | P1 | Done | - | M2 |
| 7 | ExternalDNS Private Zone | infra | P1 | Done | - | M2 |
| 8 | ArgoCD Automated Sync | infra | P0 | Done | - | M2 |
| 9 | Monitoring Stack + Dashboards | infra | P0 | In Progress | - | M2 |
| 10 | FinGuard Helm Chart Security | infra | P0 | Done | - | M3 |
| 11 | Pipeline 1 Staged Architecture | ci | P0 | Done | - | M4 |
| 12 | Pipeline 2 Security + Build + GitOps | ci | P0 | Done | - | M4 |
| 13 | OIDC Trust Policies (immutable subjects) | security | P0 | Done | - | M5 |
| 14 | Trivy Ignore File + Distroless | security | P1 | In Progress | - | M5 |
| 15 | Architecture Diagrams (Mermaid) | docs | P1 | Done | - | M6 |

## Definition of Done

An issue is **Done** when:
- [ ] Code changes merged to `main`
- [ ] All CI checks pass (Checkov, TrivY, Helm lint, YAML syntax)
- [ ] Terraform plan reviewed (for infra changes)
- [ ] Documentation updated (ARCHITECTURE.md, relevant docs)
- [ ] No suppressed failures in pipelines
- [ ] Security scans pass (or justified ignores documented)

## Tracking Progress

Progress is tracked via:
1. **GitHub Projects Board** - Visual Kanban
2. **Milestone Progress** - `% complete` per milestone
3. **Burndown** - Issues closed per sprint/week
4. **PR Metrics** - Lead time, review time, deployment frequency