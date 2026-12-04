# FinGuard architecture

FinGuard ran in a temporary development EKS environment in `eu-west-2`. Live verification showed two Ready workers and one Ready application pod using a bound 1 GiB encrypted gp3 volume with a working database readiness check. The environment was decommissioned after evidence collection. Workspace recovery through a pod replacement remains untested. [Assessment verification](ASSESSMENT.md#portfolio-verification)

## AWS infrastructure and request routing

![FinGuard in eu-west-2 showing the public EKS workers, private ingress and the Argo CD, monitoring and storage relationships](diagrams/finguard-architecture.png)

The [Stage 1 root](../infra/envs/dev/stage1-aws/main.tf) provisions Amazon VPC, EKS, a managed EC2 node group, ECR, IAM, EKS access entries and the EBS CSI add-on. The cluster version is pinned to EKS 1.32. Its private API serves in-VPC clients, and configured CIDRs restrict the public API. The two desired `t3.medium` workers are placed in the public subnets for outbound connectivity. The diagram shows the two eligible zones. Node placement is managed by EKS.

| Availability Zone | Public subnet | Private subnet |
| --- | --- | --- |
| `eu-west-2a` | `10.0.1.0/24` | `10.0.11.0/24` |
| `eu-west-2b` | `10.0.2.0/24` | `10.0.12.0/24` |

The `10.0.0.0/16` VPC uses an internet gateway for public subnets. The private route table uses the S3 gateway endpoint, and the private subnets host interface endpoints for ECR API, ECR Docker Registry, CloudWatch Logs and EC2. The development root uses the module's disabled NAT default. Cluster, node and endpoint security groups control access at their respective boundaries. [VPC variables and resources](../infra/modules/vpc/)

An authorised VPC client resolves `finguard.local` through the private Route 53 zone, then sends HTTPS traffic to the internal Network Load Balancer. The NLB used both private subnets. The ingress controller Service created the internal TCP load balancer. NGINX terminates TLS and forwards to the FinGuard ClusterIP Service. The hosted zone is associated with the VPC. The EKS workload boundary spans the managed workers. [Ingress module](../infra/modules/nginx-ingress-controller/) · [Live infrastructure evidence](screenshots/infrastructure/aws-eks-live-verification.txt)

Laptop access follows a different path. The local hosts file resolves the name to loopback, and `kubectl port-forward` tunnels the request over the EKS API to the ingress Service. The local URL is `https://finguard.local:8444`. The certificate chains to the private development CA. [Deployment and access](DEPLOYMENT.md#verify-and-access-the-deployment)

The EKS control plane uses a customer-managed KMS key for Kubernetes Secret encryption. The S3 bootstrap sets SSE-KMS as the bucket default. The two Terraform state objects checked used SSE-S3 encryption, and the development ECR repository uses AES-256. [EKS encryption configuration](../infra/modules/eks/main.tf) · [S3 bootstrap](../infra/bootstrap/main.tf) · [ECR configuration](../infra/modules/ecr/main.tf)

## Delivery and resource ownership

![FinGuard Terraform and container delivery workflows](diagrams/devsecops-delivery.png)

The S3 bootstrap enables encryption, versioning and blocked public access. Each staged root uses its own state key and S3 lock file. Pipeline 1 validates Terraform and scans with Checkov. Stage 1 creates resources and records outputs consumed by Stage 2. Stage 2 uses the live cluster endpoint and CA and bootstraps Helm releases before full planning of custom resources. The Windows runner is used for Stage 2 cluster operations. [State bootstrap](../infra/bootstrap/) · [Stage 2 root](../infra/envs/dev/stage2-k8s/main.tf) · [Pipeline 1](../.github/workflows/pipeline1-terraform.yaml)

Pipeline 2 runs application tests and gates promotion on Checkov and Trivy. It pushes the candidate to ECR before scanning by digest, signs the scanned image and writes the digest into Helm values. Argo CD pulls the chart over read-only SSH and reconciles it. EKS workers pull the pinned image from ECR. The Windows runner verifies Argo CD health and sync, image digest, rollout, health and readiness. [Verified workflow runs](screenshots/pipelines/WORKFLOW-RUNS.md)

| Owner | Managed resources |
| --- | --- |
| Stage 1 Terraform | AWS networking, EKS, managed nodes, registry, IAM and EBS CSI add-on |
| Stage 2 Terraform and Helm | Ingress, cert-manager, ExternalDNS, monitoring, Argo CD and the FinGuard Argo CD Application |
| Argo CD | Application namespace and rendered FinGuard workload resources from the chart |
| ExternalDNS and cert-manager | Private DNS records and the application TLS certificate respectively |

## Kubernetes platform and persistence

![FinGuard Kubernetes platform showing namespaces, request routing, TLS, monitoring and EBS](diagrams/kubernetes-platform.png)

The application Ingress defines the hostname, TLS Secret and routing to the Service. The ingress controller handles the connection. cert-manager uses a private CA ClusterIssuer to issue the `finguard-tls` Secret consumed by NGINX. ExternalDNS watches Ingress status and uses IRSA to write the private Route 53 alias and TXT ownership record. [cert-manager](../infra/modules/cert-manager/) · [ExternalDNS](../infra/modules/external-dns/)

The [Flask module](../app/app.py) serves the browser assets, public fixture APIs, probes and a workspace API. Authentication uses scrypt passphrase hashes and server-side session records. Mutations require an authorised session, an appropriate role and a CSRF token. Workspace data is keyed by user. Fraud rules score synthetic payments and can correlate preceding telemetry for the same account. Cyber event rules evaluate synthetic observations. The Simulation Lab generates these inputs and records the resulting payments, events and cases. Incident actions write notes, status changes and audit entries.

For the local console, the [PowerShell launcher](../scripts/start-finguard.ps1) binds loopback and opens the SQLite database in `.finguard`. In the deployed [workspace storage template](../deploy/helm/finguard/templates/workspace-storage.yaml), the EBS CSI driver provisions encrypted gp3 storage after pod scheduling. A `ReadWriteOncePod` claim lets both Gunicorn workers in the single serving pod share one database file. The `Recreate` rollout strategy briefly interrupts service, and the volume binds to the selected Availability Zone. Readiness checks database schema access. The persistent volume is retained when the claim is removed. Capturing or migrating data from the earlier per-pod temporary databases is separate from deploying the new chart. [EBS CSI documentation](https://docs.aws.amazon.com/eks/latest/userguide/ebs-csi.html) · [Kubernetes volume access modes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/#access-modes)

## Observability

The monitoring chart provides Prometheus, Grafana, kube-state-metrics and node exporter. Prometheus also collects kubelet series and scrapes FinGuard through its ServiceMonitor. Grafana's provisioned dashboards query cluster, node, pod, namespace and app data. The interval and endpoint are declared in the chart. The app exposes request counts by endpoint, method and status, a latency histogram, and sample transaction and balance gauges. Those two gauges represent the compatibility fixtures. [Monitoring module](../infra/modules/monitoring/) · [FinGuard ServiceMonitor](../deploy/helm/finguard/templates/servicemonitor.yaml)

Prometheus and Grafana use ephemeral storage in the development configuration. Alertmanager is disabled. The [evidence index](screenshots/INDEX.md) records API, deployment and connectivity observations.

## Diagram sources

Each diagram has a matching editable Draw.io source, a vector SVG and a high-resolution PNG. The [diagram source notes](diagrams/README.md) document the asset provenance and export procedure.
