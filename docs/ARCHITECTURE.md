# FinGuard architecture

The diagrams describe the FinGuard development architecture in `eu-west-2`. The rebuilt environment was verified on 3 December 2026. It had two Ready workers and one Ready application pod using a bound 1 GiB encrypted gp3 volume. Database-backed readiness returned HTTP 200. Workspace recovery through a pod replacement remains untested. [Assessment evidence](ASSESSMENT.md)

## AWS infrastructure and request routing

![FinGuard AWS, VPC and EKS topology in eu-west-2](diagrams/aws-infrastructure.png)

The [Stage 1 root](../infra/envs/dev/stage1-aws/main.tf) provisions Amazon VPC, EKS, a managed EC2 node group, ECR, IAM, EKS access entries and the EBS CSI add-on. The cluster version is pinned to EKS 1.32. Its private API serves in-VPC clients, and configured CIDRs restrict the public API. The two desired `t3.medium` workers are placed in the public subnets for outbound connectivity. The diagram shows the two eligible zones. Node placement is managed by EKS.

| Availability Zone | Public subnet | Private subnet |
| --- | --- | --- |
| `eu-west-2a` | `10.0.1.0/24` | `10.0.11.0/24` |
| `eu-west-2b` | `10.0.2.0/24` | `10.0.12.0/24` |

The `10.0.0.0/16` VPC uses an internet gateway for public subnets. The private route table uses the S3 gateway endpoint, and the private subnets host interface endpoints for ECR API, ECR Docker Registry, CloudWatch Logs and EC2. The development root uses the module's disabled NAT default. Cluster, node and endpoint security groups control access at their respective boundaries. [VPC variables and resources](../infra/modules/vpc/)

A VPC client queries the private Route 53 zone and reaches the internal Network Load Balancer. NGINX terminates TLS and forwards to the FinGuard ClusterIP Service. cert-manager issues the ingress certificate from the development CA, and ExternalDNS uses a service-account IAM role to reconcile the private alias and TXT ownership records. The hosted zone is an AWS service associated with the VPC. The EKS workload boundary is logical and spans the worker subnets. [Ingress module](../infra/modules/nginx-ingress-controller/) · [cert-manager](../infra/modules/cert-manager/) · [ExternalDNS](../infra/modules/external-dns/)

## Delivery and resource ownership

![FinGuard Terraform and container delivery workflows](diagrams/devsecops-delivery.png)

The S3 bootstrap enables encryption, versioning and blocked public access. Each staged root uses its own state key and S3 lock file. Pipeline 1 validates Terraform and scans with Checkov. Stage 1 creates resources and records outputs consumed by Stage 2. Stage 2 uses the live cluster endpoint and CA and bootstraps Helm releases before full planning of custom resources. The Windows runner is used for Stage 2 cluster operations. [State bootstrap](../infra/bootstrap/) · [Stage 2 root](../infra/envs/dev/stage2-k8s/main.tf) · [Pipeline 1](../.github/workflows/pipeline1-terraform.yaml)

Pipeline 2 runs application tests and gates promotion on Checkov and Trivy. It pushes the candidate to ECR before scanning by digest, signs the scanned image and writes the digest into Helm values. Argo CD reads the chart from the private GitHub repository over SSH with a read-only deploy key. The Windows runner verifies Argo CD health and sync, the deployed image digest, rollout and service checks. [Pipeline 2](../.github/workflows/pipeline2-security-docker-k8s.yaml) · [Verified application rollout](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689)

| Owner | Managed resources |
| --- | --- |
| Stage 1 Terraform | AWS networking, EKS, managed nodes, registry, IAM and EBS CSI add-on |
| Stage 2 Terraform and Helm | Ingress, cert-manager, ExternalDNS, monitoring, Argo CD and the FinGuard Argo CD Application |
| Argo CD | Application namespace and rendered FinGuard workload resources from the chart |
| ExternalDNS and cert-manager | Private DNS records and the application TLS certificate respectively |

## Application and persistence

![FinGuard browser, Flask routes, authentication, rule engines, incidents, SQLite and metrics](diagrams/application-architecture.png)

The [Flask module](../app/app.py) serves the browser assets, public fixture APIs, probes and a workspace API. Authentication uses scrypt passphrase hashes and server-side session records. Mutations require an authorised session, an appropriate role and a CSRF token. Workspace data is keyed by user. Fraud rules score synthetic payments and can correlate preceding telemetry for the same account. Cyber event rules evaluate synthetic observations. The Simulation Lab generates these inputs and records the resulting payments, events and cases. Incident actions write notes, status changes and audit entries.

For the local console, the [PowerShell launcher](../scripts/start-finguard.ps1) binds loopback and opens the SQLite database in `.finguard`. In the latest [workspace storage template](../deploy/helm/finguard/templates/workspace-storage.yaml), the EBS CSI driver provisions encrypted gp3 storage after pod scheduling. A `ReadWriteOncePod` claim lets both Gunicorn workers in the single serving pod share one database file. The `Recreate` rollout strategy briefly interrupts service, and the volume binds to the selected Availability Zone. Readiness checks database schema access. The persistent volume is retained when the claim is removed. Capturing or migrating data from the earlier per-pod temporary databases is separate from deploying the new chart. [EBS CSI documentation](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) · [Kubernetes volume access modes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/#access-modes)

## Observability

The monitoring chart provides Prometheus, Grafana, kube-state-metrics and node exporter. Prometheus also collects kubelet series and scrapes FinGuard through its ServiceMonitor. Grafana's provisioned dashboards query cluster, node, pod, namespace and app data. The interval and endpoint are declared in the chart. The app exposes request counts by endpoint, method and status, a latency histogram, and sample transaction and balance gauges. Those two gauges represent the compatibility fixtures. [Monitoring module](../infra/modules/monitoring/) · [FinGuard ServiceMonitor](../deploy/helm/finguard/templates/servicemonitor.yaml)

The historic deployment used ephemeral monitoring storage in development. A subsequent environment would need its own retention and recovery decisions. The direct API, deployment and connectivity observations are in the [assessment evidence](ASSESSMENT.md).

## Diagram sources

Each diagram has a matching editable Draw.io source, a vector SVG and a high-resolution PNG. The [diagram source notes](diagrams/README.md) document the asset provenance and export procedure.
