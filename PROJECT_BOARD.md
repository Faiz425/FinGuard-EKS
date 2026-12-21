# FinGuard local assessment board

> Historical record of the original NGINX-based project. The Envoy Gateway migration is documented in the current project README.

Updated 3 December 2026. Move a ticket to Verified when its acceptance check passes. The supporting command output, workflow runs and screenshots are indexed in the [assessment evidence](docs/ASSESSMENT.md).

| Ticket | Criterion | Marks | Status | Acceptance check and evidence |
| --- | --- | ---: | --- | --- |
| TB-001 | Board and tickets | 10 | Local | Work is tracked on this board with acceptance checks and evidence. The assessor will decide whether this local format satisfies the ticketing criterion. |
| TB-002 | Terraform AWS infrastructure | 15 | Verified | Stage 1 plan and apply passed. EKS 1.32 was ACTIVE with two Ready nodes and the app image in ECR. [Stage 1](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) |
| TB-003 | NGINX Ingress Controller | 10 | Verified | The Helm release was deployed. CA-validated requests returned HTTP 200 through the private ingress for the dashboard and APIs. |
| TB-004 | Prometheus and Grafana | 15 | Verified | Prometheus returned host, container, object and app metrics. Grafana returned all five dashboards by UID and each checked panel query returned live data. |
| TB-005 | Pipeline 1 Terraform | 10 | Verified | Stage 1 plan and apply, Stage 2 bootstrap, and Stage 2 full apply all passed. [Job records](docs/screenshots/pipelines/WORKFLOW-RUNS.md) |
| TB-006 | Pipeline 2 security, Docker, Kubernetes | 30 | Verified | Application tests, Checkov and Trivy scans, ECR push, signing, GitOps update and post-deployment verification passed. [Successful release](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) |
| TB-007 | Argo CD | 15 | Verified | Argo CD used the private repository with a read-only deploy key. FinGuard reported Synced and Healthy. |
| TB-008 | Architecture | 10 | Documented | Deployment, traffic, DNS, monitoring and ownership diagrams document the verified staged design. [Original editable architecture](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.drawio) |
| TB-009 | Helm | 10 | Verified | Lint and rendered-manifest scans passed, Argo CD synced the application, and its workload bound the encrypted workspace claim. [Live infrastructure evidence](docs/screenshots/infrastructure/aws-eks-live-verification.txt) |
| TB-010 | cert-manager | 10 | Verified | Both issuers and the development CA reported Ready. The Ingress certificate was Ready and verified with its CA over HTTPS. |
| TB-011 | ExternalDNS | 10 | Verified | ExternalDNS published the private Route 53 A alias and TXT record. FinGuard resolved to private addresses inside EKS. |

The listed criteria total 145 points. The rubric states 150 points.
