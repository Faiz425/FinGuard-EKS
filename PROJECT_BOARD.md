# FinGuard — Project Board & Implementation Backlog

**Project:** FinGuard  
**Cloud provider:** AWS  
**AWS region:** `eu-west-2` (London)  
**Infrastructure:** Terraform, Amazon EKS, Kubernetes  
**CI/CD:** GitHub Actions  
**GitOps:** ArgoCD  
**Budget ceiling:** £30  
**Target spend:** £20  
**Project status:** Planning

---

## 1. Project Overview

FinGuard is a cloud-native personal finance tracking application deployed to Amazon EKS.

The application will use synthetic financial data and demonstrate the design, deployment, automation, monitoring and security of a Kubernetes-based application running on AWS.

The project will demonstrate practical DevOps, Platform Engineering and DevSecOps skills through:

- Infrastructure as Code using reusable Terraform modules.
- AWS networking, IAM and EKS configuration.
- Containerisation and image security scanning.
- Automated CI/CD using GitHub Actions.
- Kubernetes application deployment and ingress routing.
- GitOps deployment using ArgoCD.
- Monitoring using Prometheus and Grafana.
- TLS certificate and DNS automation where feasible.
- Documentation, architecture diagrams and evidence of implementation.

**Important:** The project is a demonstration environment, not a production financial service. It will not connect to real bank accounts or process real financial information.

---

## 2. Marking Criteria and Scoring

| Category | Points | Classification |
|---|---:|---|
| Board / Tickets | 10 | Core |
| Terraform for AWS Infrastructure | 15 | Core |
| NGINX Ingress Controller | 10 | Core |
| Monitoring Setup | 15 | Core |
| Pipeline 1: Terraform | 10 | Core |
| Pipeline 2: Security, Docker and Kubernetes | 30 | Core |
| ArgoCD Integration | 15 | Bonus |
| Architecture | 10 | Bonus |
| Helm | 10 | Bonus |
| CertManager | 10 | Bonus |
| ExternalDNS | 10 | Bonus |
| **TOTAL** | **150** | |

**Delivery strategy:** Complete and evidence the 90 core points before spending time or money on bonus features.

---

# 3. Implementation Backlog

## Phase 1 — Project Management and Planning

### FG-001 — Set up GitHub repository and project board

**Points: 10**

- [ ] Create and configure the FinGuard GitHub repository.
- [ ] Create a GitHub Projects board.
- [ ] Add all implementation tickets from this backlog.
- [ ] Organise tickets into actionable tasks.
- [ ] Create labels for `Infrastructure`, `Kubernetes`, `CI/CD`, `Security`, `Monitoring`, `Documentation` and `Bonus`.
- [ ] Track progress using Todo, In Progress, Review and Done.
- [ ] Link relevant pull requests and commits to tickets.

**Acceptance criteria:**
- Project board is accessible and organised.
- Work is broken down into manageable tasks.
- Progress can be demonstrated through completed tickets.

### FG-002 — Establish architecture and technical decisions

- [ ] Confirm AWS region: `eu-west-2`.
- [ ] Confirm the £30 maximum project budget.
- [ ] Document the planned AWS and Kubernetes architecture.
- [ ] Identify resources that generate recurring charges.
- [ ] Establish a deployment and teardown strategy.
- [ ] Document any temporary compromises made to reduce costs.

**Acceptance criteria:**
- Architecture and key technical decisions are documented.
- AWS cost risks are understood before provisioning.

---

## Phase 2 — AWS Infrastructure with Terraform

### FG-003 — Configure Terraform remote state

**Part of the 15 Terraform points**

- [ ] Create an S3 bucket for Terraform state.
- [ ] Enable versioning and encryption.
- [ ] Configure state locking using the S3 lockfile mechanism, supported by the selected Terraform version.
- [ ] Restrict access to the state bucket.
- [ ] Configure the Terraform backend.
- [ ] Verify remote state access.

**Acceptance criteria:**
- Terraform state is stored remotely.
- State locking prevents concurrent state operations.
- State access is appropriately restricted.

### FG-004 — Build reusable Terraform VPC module

- [ ] Create a reusable VPC module.
- [ ] Configure a VPC with an appropriate CIDR range.
- [ ] Define public and private subnet resources across two Availability Zones.
- [ ] Configure an Internet Gateway.
- [ ] Configure route tables and subnet associations.
- [ ] Create security groups with restricted rules.
- [ ] Avoid deploying a NAT Gateway by default because of its recurring cost.
- [ ] Document the networking and egress design.

**Acceptance criteria:**
- VPC infrastructure is provisioned through Terraform.
- Networking resources are reusable and modular.
- Public and private subnet architecture is documented.

### FG-005 — Provision Amazon EKS using Terraform

- [ ] Create a reusable EKS Terraform module.
- [ ] Configure the EKS control plane.
- [ ] Configure cluster IAM roles and permissions.
- [ ] Configure worker node IAM roles.
- [ ] Provision a managed node group.
- [ ] Configure Kubernetes API endpoint access securely.
- [ ] Apply appropriate security groups.
- [ ] Configure the AWS provider for `eu-west-2`.
- [ ] Verify cluster connectivity using `kubectl`.
- [ ] Document any cost-driven deviations from the intended private-worker architecture.

**Acceptance criteria:**
- EKS cluster is provisioned using Terraform.
- Worker nodes successfully join the cluster.
- IAM and security groups follow least-privilege principles.
- Infrastructure can be recreated and destroyed through Terraform.

**Budget constraint:** Begin with the smallest practical worker configuration. Do not provision additional nodes unless necessary. Avoid extended-support Kubernetes versions and check the selected version's support status.

---

## Phase 3 — Kubernetes and NGINX Ingress

### FG-006 — Deploy NGINX Ingress Controller

**Points: 10**

- [ ] Install NGINX Ingress Controller into EKS.
- [ ] Configure the appropriate Kubernetes resources.
- [ ] Create an Ingress resource for FinGuard.
- [ ] Configure routing to the application service.
- [ ] Verify traffic reaches the application.
- [ ] Test routing and troubleshoot connectivity.
- [ ] Capture evidence of successful ingress routing.

**Acceptance criteria:**
- NGINX Ingress Controller is running.
- Ingress resources route traffic to FinGuard.
- Application routing is demonstrated.

**Budget constraint:** Start with port-forwarding or another low-cost testing method. An external AWS load balancer is optional and must be cost-checked before creation. If the rubric requires an externally reachable endpoint, document that distinction rather than claiming port-forwarding fulfils it.

---

## Phase 4 — Monitoring and Observability

### FG-007 — Deploy Prometheus

**Part of the 15 Monitoring points**

- [ ] Deploy Prometheus into Kubernetes.
- [ ] Configure Kubernetes service discovery and scraping.
- [ ] Collect cluster and node metrics.
- [ ] Collect pod and namespace metrics.
- [ ] Configure application metrics where available.
- [ ] Verify Prometheus targets are healthy.

**Acceptance criteria:**
- Prometheus is operational.
- Relevant cluster and application metrics are collected.

### FG-008 — Deploy Grafana dashboards

- [ ] Deploy Grafana.
- [ ] Configure Prometheus as a data source.
- [ ] Create a Kubernetes monitoring dashboard.
- [ ] Display CPU and memory utilisation.
- [ ] Display pod and node status.
- [ ] Display namespace-level metrics.
- [ ] Include application metrics where available.
- [ ] Capture dashboard evidence.

**Acceptance criteria:**
- Grafana successfully queries Prometheus.
- A working dashboard displays meaningful cluster metrics.

**Budget constraint:** Use lightweight monitoring configurations and avoid unnecessary persistent storage.

---

## Phase 5 — Pipeline 1: Terraform CI/CD

### FG-009 — Build Terraform GitHub Actions pipeline

**Points: 10**

- [ ] Create a GitHub Actions workflow for Terraform.
- [ ] Configure Terraform formatting checks.
- [ ] Run Terraform validation.
- [ ] Run Checkov infrastructure security scans.
- [ ] Generate Terraform plans.
- [ ] Configure manual approval before infrastructure deployment.
- [ ] Configure GitHub OIDC authentication with AWS.
- [ ] Use short-lived AWS credentials rather than long-lived access keys.
- [ ] Add appropriate failure handling.
- [ ] Verify the workflow through a pull request.

**Acceptance criteria:**
- Terraform checks run automatically.
- Security scanning is integrated.
- Terraform plans are generated and reviewed.
- Infrastructure deployment is gated by approval.
- AWS authentication uses GitHub OIDC.

---

## Phase 6 — Pipeline 2: Security, Docker and Kubernetes

### FG-010 — Implement infrastructure security scanning

**Part of the 30 Pipeline 2 points**

- [ ] Integrate Checkov into the CI/CD workflow.
- [ ] Scan Terraform configuration.
- [ ] Identify and remediate relevant security findings.
- [ ] Configure pipeline failure conditions for serious findings.
- [ ] Document scan results.

**Acceptance criteria:**
- Checkov scans execute automatically.
- Findings are reviewed and remediated where appropriate.

### FG-011 — Containerise the FinGuard application

- [ ] Inspect the supplied application and identify its runtime requirements.
- [ ] Create an appropriate Dockerfile.
- [ ] Build the application image.
- [ ] Apply container security best practices.
- [ ] Avoid running the container as root.
- [ ] Add health-check support.
- [ ] Test the container locally.
- [ ] Document the image build process.

**Acceptance criteria:**
- FinGuard runs successfully inside Docker.
- Container configuration follows sensible security practices.

### FG-012 — Implement Docker security and Kubernetes deployment pipeline

- [ ] Integrate Trivy image scanning.
- [ ] Configure appropriate vulnerability checks.
- [ ] Build the Docker image through GitHub Actions.
- [ ] Authenticate to Amazon ECR.
- [ ] Push the image to ECR.
- [ ] Configure Kubernetes Deployment and Service manifests.
- [ ] Configure image references and versioning.
- [ ] Deploy the application to EKS.
- [ ] Verify rollout status and application health.
- [ ] Implement failure handling and deployment verification.

**Acceptance criteria:**
- Docker images are scanned before deployment.
- Images are pushed to Amazon ECR.
- Kubernetes deployment is automated.
- Application runs successfully in EKS.
- Failed deployments are detected by the pipeline.

---

## Phase 7 — Bonus: ArgoCD GitOps

### FG-013 — Install ArgoCD

**Points: 15**

- [ ] Install ArgoCD into EKS.
- [ ] Configure access to the Git repository.
- [ ] Create an ArgoCD application.
- [ ] Configure the application source and destination.
- [ ] Configure automated synchronisation where appropriate.

### FG-014 — Implement GitOps deployment

- [ ] Connect ArgoCD to the FinGuard deployment manifests.
- [ ] Verify ArgoCD detects repository changes.
- [ ] Demonstrate automated synchronisation.
- [ ] Demonstrate application health and sync status.
- [ ] Capture evidence of GitOps deployment.

**Acceptance criteria:**
- ArgoCD manages the application deployment.
- Changes committed to Git can be synchronised to EKS.
- GitOps behaviour is demonstrated.

---

## Phase 8 — Bonus: Architecture Documentation

### FG-015 — Create architecture diagrams

**Points: 10**

- [ ] Create a high-level AWS architecture diagram.
- [ ] Show the VPC and subnet layout.
- [ ] Show the EKS control plane and worker nodes.
- [ ] Show NGINX Ingress and application services.
- [ ] Show the CI/CD deployment flow.
- [ ] Show the GitOps workflow.
- [ ] Show monitoring and observability components.
- [ ] Document key security controls.
- [ ] Document cost-saving compromises.

**Acceptance criteria:**
- Architecture diagrams are clear and accurate.
- Diagrams reflect the actual implementation, not just the intended design.
- Deployment and service communication are documented.

---

## Phase 9 — Bonus: Helm

### FG-016 — Create FinGuard Helm chart

**Points: 10**

- [ ] Create a Helm chart for FinGuard.
- [ ] Define chart metadata and dependencies if required.
- [ ] Configure Deployment templates.
- [ ] Configure Service templates.
- [ ] Configure Ingress templates.
- [ ] Add configurable values.
- [ ] Configure resource requests and limits.
- [ ] Validate the chart using Helm lint.
- [ ] Install and upgrade the application using Helm.

**Acceptance criteria:**
- FinGuard can be deployed using Helm.
- Configuration is reusable and environment-aware.
- Helm deployment is demonstrated.

---

## Phase 10 — Bonus: CertManager

### FG-017 — Deploy CertManager

**Points: 10**

- [ ] Install CertManager into EKS.
- [ ] Configure the required Kubernetes custom resources.
- [ ] Create an appropriate Issuer or ClusterIssuer.
- [ ] Configure a certificate for the FinGuard Ingress.
- [ ] Verify certificate issuance and renewal behaviour.

**Acceptance criteria:**
- CertManager is running.
- Certificate resources are managed through Kubernetes.
- TLS configuration is demonstrated.

**Budget constraint:** Begin with a self-signed certificate to demonstrate certificate management without buying a domain. Let's Encrypt integration is an optional extension requiring a suitable domain and reachable validation endpoint.

---

## Phase 11 — Bonus: ExternalDNS

### FG-018 — Configure ExternalDNS

**Points: 10**

- [ ] Install ExternalDNS into EKS.
- [ ] Configure AWS IAM permissions using a restricted identity.
- [ ] Configure Route53 access.
- [ ] Configure domain ownership and record filtering.
- [ ] Connect ExternalDNS to Kubernetes Ingress resources.
- [ ] Verify DNS records are created and updated.

**Acceptance criteria:**
- ExternalDNS monitors the configured Kubernetes resources.
- DNS records are managed automatically in Route53.
- IAM permissions are restricted appropriately.

**Budget constraint:** Defer this until a suitable domain and hosted zone are available. Do not purchase a domain just to complete this bonus criterion.

---

## Phase 12 — Final Documentation and Evidence

### FG-019 — Complete project documentation

- [ ] Write the project overview and objectives.
- [ ] Document the technology stack.
- [ ] Document the architecture.
- [ ] Explain how to deploy the application.
- [ ] Document CI/CD workflows.
- [ ] Document security controls.
- [ ] Document monitoring and dashboards.
- [ ] Include troubleshooting guidance.
- [ ] Document known limitations and cost-driven compromises.

### FG-020 — Capture marking evidence

- [ ] GitHub Projects board and completed tickets.
- [ ] Terraform modules and successful deployment evidence.
- [ ] EKS cluster and healthy worker nodes.
- [ ] NGINX Ingress routing.
- [ ] Prometheus targets.
- [ ] Grafana dashboard.
- [ ] Terraform GitHub Actions workflow.
- [ ] Checkov scan results.
- [ ] Trivy scan results.
- [ ] Docker image in ECR.
- [ ] Successful Kubernetes deployment.
- [ ] ArgoCD synchronisation.
- [ ] Helm deployment.
- [ ] CertManager certificate status.
- [ ] ExternalDNS record management, if implemented.
- [ ] Architecture diagrams.

### FG-021 — AWS cost verification and teardown

- [ ] Review AWS Cost Explorer and billing.
- [ ] Check EKS cluster and node group resources.
- [ ] Delete Kubernetes Services of type LoadBalancer.
- [ ] Remove unnecessary EBS volumes and snapshots.
- [ ] Check for NAT Gateways and Elastic IPs.
- [ ] Remove unused load balancers.
- [ ] Destroy Terraform-managed infrastructure.
- [ ] Verify no unintended billable resources remain.
- [ ] Retain useful project evidence and documentation.
- [ ] Review the S3 Terraform state bucket separately before deleting it.

**Acceptance criteria:**
- The AWS environment is safely torn down.
- No unnecessary resources are left running.
- Final implementation evidence is retained.

---

# 4. AWS Budget Guardrails

**Hard maximum: £30**

**Target spend: £20**

The budget is a spending limit, not a target to exhaust.

| Resource | Budget decision |
|---|---|
| EKS control plane | Deploy only for a short, planned period |
| EC2 worker nodes | Start with one small suitable node |
| NAT Gateway | Avoid by default |
| RDS | Do not provision |
| ECR | Use a small number of images and clean up old images |
| Load Balancers | Avoid until needed and cost-checked |
| Route53 domain | Do not purchase |
| Prometheus/Grafana | Use lightweight configurations |
| S3 Terraform state | Keep small; remove only after preserving required state |
| ExternalDNS | Defer until a domain is available |

### Cost-control rules

1. Build and test the application locally before provisioning AWS infrastructure.
2. Use the existing local Kubernetes environment wherever possible.
3. Do not leave EKS running overnight or over weekends unless necessary.
4. Check AWS pricing before creating billable resources.
5. Set AWS Budget alerts at sensible thresholds, such as £10, £20 and £25.
6. Remember that AWS Budget alerts are not hard spending caps and may be delayed.
7. Check for resources created by Kubernetes controllers before destroying infrastructure.
8. Verify the account is clear of unwanted billable resources after teardown.

**Networking note:** The intended architecture should show private worker nodes and public ingress subnets. The low-cost lab implementation may need a documented temporary networking compromise to avoid NAT Gateway charges. Do not describe that compromise as production-ready.

---

# 5. Project Definition of Done

FinGuard is considered complete when:

- [ ] The core application runs successfully.
- [ ] AWS infrastructure is provisioned through reusable Terraform modules.
- [ ] EKS runs the FinGuard application.
- [ ] NGINX Ingress routes application traffic.
- [ ] Prometheus and Grafana provide monitoring.
- [ ] Terraform CI/CD is operational.
- [ ] Security scanning is integrated.
- [ ] Docker images are built and pushed to ECR.
- [ ] Kubernetes deployments are automated.
- [ ] All implemented features have supporting evidence.
- [ ] Architecture and deployment documentation are complete.
- [ ] AWS resources are safely destroyed after testing.

Bonus criteria should be completed where time and budget permit.

---

# 6. Recommended Implementation Order

| Order | Workstream | Points |
|---:|---|---:|
| 1 | Board and project planning | 10 |
| 2 | Terraform AWS infrastructure | 15 |
| 3 | NGINX Ingress | 10 |
| 4 | Monitoring | 15 |
| 5 | Terraform pipeline | 10 |
| 6 | Security, Docker and Kubernetes pipeline | 30 |
| 7 | Architecture documentation | 10 |
| 8 | Helm | 10 |
| 9 | ArgoCD | 15 |
| 10 | CertManager | 10 |
| 11 | ExternalDNS | 10 |
| | **Total** | **150** |

**Strategy:** Secure the core 90 points first. Then complete the bonus features in order of value, feasibility and cost. Do not sacrifice a working, well-documented core project to chase expensive bonus infrastructure.