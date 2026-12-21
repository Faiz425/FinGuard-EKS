# FinGuard architecture

[Animated AWS architecture](diagrams/finguard-architecture.gif) · [Static AWS architecture](diagrams/finguard-architecture.png) · [Original NGINX deployment](screenshots/INDEX.md)

## Network and platform ownership

- **Stage 1** owns the VPC, control plane, node group, add-ons, IAM and ECR. The AWS-managed EKS control plane serves an API with private access and optional allowlisted public access. The managed node group uses an EC2 Auto Scaling group to run AL2023 workers across both private subnets. Both private route tables send S3 traffic through the VPC gateway endpoint and default traffic through the zonal NAT gateway in `eu-west-2a`.
- **Stage 2** owns Envoy Gateway and its bundled CRDs, the GatewayClass, Gateway, TLS certificates, redirect and platform routes. It also owns the LBC, ExternalDNS and its private hosted zone, cert-manager, monitoring and the Argo CD bootstrap. The platform chart packages the Gateway resources so its CRDs can be installed first without Terraform planning their OpenAPI schemas against a fresh API server.
- **Argo CD** compares the FinGuard app chart with Git and reconciles only after an operator requests a sync. The AppProject limits its source, target namespace and resource kinds. The application owns its HTTPRoute, Service, Deployment, NetworkPolicy, ServiceMonitor, verifier RBAC and workspace storage. An Argo health check evaluates route acceptance and resolved references at the current generation.

The Envoy Gateway controller translates Gateway API resources and manages the proxy Deployment and Service. The EKS proxy uses two replicas, best-effort zone spreading and a disruption budget that preserves one replica during voluntary evictions. AWS LBC processes the Service through `service.k8s.aws/nlb` and registers Envoy pod IPs. The NLB carries TCP on ports 80 and 443. Envoy uses the HTTPRoute's Service reference to select the FinGuard pod endpoint. ExternalDNS watches routes against the designated Gateway and manages alias and TXT records in one private hosted zone associated with the VPC. [Envoy compatibility matrix](https://gateway.envoyproxy.io/news/releases/matrix/) · [AWS NLB configuration](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/service/annotations/) · [ExternalDNS Gateway source](https://github.com/kubernetes-sigs/external-dns/blob/master/docs/sources/gateway-api.md)

## Listener and backend boundaries

| HTTPS hostname | Route namespace | Backend Service and port |
| --- | --- | --- |
| `finguard.local` | `finguard` | `finguard:80` |
| `argocd.finguard.local` | `argocd` | `argocd-server:80` |
| `prometheus.finguard.local` | `monitoring` | `kube-prometheus-stack-prometheus:9090` |
| `grafana.finguard.local` | `monitoring` | `kube-prometheus-stack-grafana:80` |

Each HTTPS listener selects the route’s namespace by the Kubernetes namespace-name label. Each backend is in its route’s own namespace. The HTTP listener accepts the shared redirect route from the Gateway namespace. cert-manager issues one leaf certificate per hostname from the private CA and stores the leaf Secrets alongside the Gateway. TLS terminates at Envoy and upstream traffic uses HTTP, including Argo CD’s UI and gRPC-Web endpoint.

## Security and state

FinGuard runs as UID/GID 10001 with seccomp, dropped capabilities and a read-only root. It does not mount its ServiceAccount token. Its NetworkPolicy permits ingress to the app port from the selected Envoy and Prometheus pods, and disallows egress. EKS VPC CNI enables policy enforcement. ExternalDNS can change records only in the project’s hosted zone. The CI release-verifier EKS group can read only the named Application, Deployment, Gateway and HTTPRoute. Terraform’s protected apply and destroy roles need cluster-level access to install and remove CRDs and Helm platform releases.

The SQLite PVC requests `ReadWriteOncePod` on encrypted gp3 with `WaitForFirstConsumer` and `Retain`. The EBS CSI driver provisions the volume in the first consumer's Availability Zone. A replacement pod needs a worker in that same zone to mount the volume. Recreate updates allow one writer and stop the old pod first. The kind overlay substitutes its local StorageClass and `ReadWriteOnce` while preserving one pod and the same paths.

## Monitoring

Prometheus scrapes the application ServiceMonitor plus PodMonitors for the Envoy controller and proxies. Grafana uses the existing Prometheus data source. The Gateway dashboard tracks the downstream request counter and latency histogram, upstream 5xx responses and scrape availability. Monitoring storage is ephemeral in the dev configuration. Alertmanager is disabled.

AWS service icons use the official AWS architecture asset kit. Kubernetes and project icons use the CNCF artwork and the original project diagram assets. [AWS icons](https://aws.amazon.com/architecture/icons/) · [CNCF artwork](https://github.com/cncf/artwork)
