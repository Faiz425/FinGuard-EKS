# FinGuard assessment evidence

> Historical record of the original NGINX-based project. The Envoy Gateway migration is documented in the current project README.

FinGuard was verified on EKS in `eu-west-2` on 2 and 3 December 2026. The rebuilt `finguard-dev` environment was active during evidence collection and was subsequently decommissioned. The supplied core and bonus criteria total 145 points against the stated 150. The criterion for the remaining five points is unspecified. [Evidence inventory](screenshots/INDEX.md)

## Evidence by criterion

| Criterion | Marks | Implementation | Verification and observed result | Status | Evidence boundary and limitations |
| --- | ---: | --- | --- | --- | --- |
| Board and tickets | 10 | [Local ticket board](../PROJECT_BOARD.md) | Eleven actionable tickets track acceptance evidence. The board is kept local by request. | Ready for assessment. Confirm whether the assessor accepts a local board. | The local format is for assessor review. No points have been awarded. |
| Terraform AWS infrastructure | 15 | [Stage 1](../infra/envs/dev/stage1-aws/main.tf) and [modules](../infra/modules/) | The verified EKS 1.32 cluster was ACTIVE with two Ready workers, an ECR repository and an internal load balancer. [AWS and Kubernetes output](screenshots/infrastructure/aws-eks-live-verification.txt) | Verified | The final Stage 1 apply succeeded. The preceding failed attempt remains in the [workflow evidence](screenshots/pipelines/WORKFLOW-RUNS.md). [Successful Stage 1 run](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47141121429) |
| NGINX Ingress Controller | 10 | [Ingress controller module](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/infra/modules/nginx-ingress-controller/main.tf) and [FinGuard Ingress](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/deploy/helm/finguard/templates/ingress.yaml) | The current ingress published the internal NLB hostname. The dashboard, health, readiness, balance and transactions endpoints returned HTTP 200 through the CA-verified ingress port forward. [Live endpoint results](screenshots/infrastructure/live-application-and-monitoring.txt) | Verified | The browser used a loopback hosts entry. Route 53 alias verification was performed separately. [Infrastructure output](screenshots/infrastructure/aws-eks-live-verification.txt). |
| Monitoring setup | 15 | [Monitoring module and dashboards](../infra/modules/monitoring/main.tf) and [ServiceMonitor](../deploy/helm/finguard/templates/servicemonitor.yaml) | The current FinGuard scrape target was up. All six requested Prometheus queries returned series. Earlier Grafana verification returned live series for a checked panel on each of the five dashboards. [Live query output](screenshots/infrastructure/live-application-and-monitoring.txt) | Verified | The account balance and transaction gauges represent synthetic fixtures. [Original service and monitoring diagram](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.png). |
| Pipeline 1 Terraform | 10 | [Terraform workflow](../.github/workflows/pipeline1-terraform.yaml) | GitHub confirmed a successful Stage 1 plan and apply, a successful Stage 2 bootstrap and a successful full Stage 2 apply. [GitHub job evidence](screenshots/pipelines/WORKFLOW-RUNS.md) | Verified | During an earlier deployment, a successful Stage 2 apply updated five dashboard ConfigMaps and the subsequent full plan reported no changes. [Earlier Stage 2 plan](https://github.com/Faiz425/FinGuard-EKS/actions/runs/46993250243). |
| Pipeline 2 security, Docker, Kubernetes | 30 | [Application workflow](../.github/workflows/pipeline2-security-docker-k8s.yaml), [Dockerfile](../app/Dockerfile) and [chart](../deploy/helm/finguard/) | The current successful run passed application tests, Checkov, Trivy, ECR push, signing, GitOps update and the post-deployment job. [Release workflow](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47151090689) | Verified | The preceding run failed post-deployment verification. Live Kubernetes output ties the verified deployment to its Git revision and image digest. [Live infrastructure verification](screenshots/infrastructure/aws-eks-live-verification.txt). |
| Argo CD integration | 15 | [Argo CD Terraform module](../infra/modules/argocd/main.tf) | The rebuilt application was Synced and Healthy at the verified Git revision. GitOps uses a repository-scoped read-only SSH deploy key. | Verified | [Live revision, repository and image](screenshots/infrastructure/aws-eks-live-verification.txt). |
| Architecture | 10 | [Original AWS architecture](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.png) | The deployment and traffic diagrams map the staged Terraform, internal NLB, DNS, TLS, Grafana and Argo CD ownership boundaries. | Documented | [Original editable architecture](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.drawio). |
| Helm | 10 | [Application chart](../deploy/helm/finguard/) and [Stage 2 root](../infra/envs/dev/stage2-k8s/main.tf) | Local lint and rendering passed. Argo CD synced the application chart, one pod was Ready, and the workspace claim was bound to an encrypted gp3 volume. | Verified | Recovery through a pod replacement remains untested. [Workspace template](../deploy/helm/finguard/templates/workspace-storage.yaml). |
| cert-manager | 10 | [cert-manager module](../infra/modules/cert-manager/main.tf) | `kubectl get clusterissuer` and `kubectl get certificate -A` showed Ready issuers, the development CA, and `finguard-tls`. HTTPS validated using the development CA. | Verified | Historical private CA validation. The local launcher uses loopback HTTP. [Original ingress and certificate relationships](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.png). |
| ExternalDNS | 10 | [ExternalDNS module](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/infra/modules/external-dns/main.tf) | ExternalDNS logged creation of the private `finguard.local` A alias and TXT ownership record. Route 53 returned both records and a pod resolved the alias to private addresses. The ExternalDNS role trusted the live EKS OIDC issuer and the private zone was associated with the cluster VPC. | Verified | Historical private zone and alias checks. The local launcher needs no hosted zone. [Original DNS relationships](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.png). |

The 2 December release used digest `sha256:cf14bb3d49c24aedb756d173e6151beddc103e4690542c0bcd03796852cef559`. Argo CD reported Synced and Healthy at Git revision `2cc5ac6b60712e2ae4d5a0b557eb67c34ac12b3b` with two Ready replicas. Checkov passed 95 checks on the rendered chart with the image digest policy enabled.

On 3 December, the upgraded console passed the image signing, scanning, and EKS rollout jobs at digest `sha256:39863ad8e9ea4e0dcd498e4935b403bc1d818ee446156c3a094babe930203ca9`. [Console release workflow](https://github.com/Faiz425/FinGuard-EKS/actions/runs/47001959798).

An earlier teardown was followed by a new deployment on 3 December. The rebuilt cluster was created at 14:47 UTC. Stage 1 apply, Stage 2 bootstrap, Stage 2 apply and Pipeline 2 all succeeded. The deployment checks confirmed private DNS, the internal NLB, Ready TLS issuers and certificates, and CA-verified HTTP 200 responses for health and readiness. A preceding Stage 1 attempt failed and is retained in the workflow history. [GitHub job evidence](screenshots/pipelines/WORKFLOW-RUNS.md) · [Live infrastructure verification](screenshots/infrastructure/aws-eks-live-verification.txt)

The live synthetic authorised push payment scenario generated a payment and linked incident. The browser fetched the same authenticated workspace and simulation after reload. The review checked the payment's score and rule contributions and captured the workspace audit trail. No pod replacement was performed. [Live browser and endpoint evidence](screenshots/INDEX.md#application-on-eks)

## Portfolio verification

The following checks ran locally in the Windows workspace on 3 December 2026. Browser captures used a separate SQLite database, a synthetic analyst identity and a 1440 × 900 viewport.

| Check | Observed result |
| --- | --- |
| `python -B -m unittest discover -s app -v` | All 12 tests passed. They cover the public API contracts, health and readiness, Prometheus metrics, registration, session controls, rate limiting, private workspaces, scoring and case and simulation operations. |
| PowerShell launcher | The console bound to IPv4 loopback on port 8080 and answered at `http://localhost:8080`. An attempted duplicate launch reported the owning PID. Ctrl+C closed the listener and a subsequent launch recovered the same database. |
| HTTP and SQLite | The fixed balance and five transactions matched the previous public API contract. `/health`, `/ready`, `/metrics` and `/favicon.svg` responded. A demo analyst signed in after restart and retrieved the same simulation and linked incidents. The pre-existing user database was checked locally without printing its contents. |
| Browser | A synthetic analyst registered and ran account takeover, APP fraud and ransomware telemetry scenarios. Registration keyboard focus, global search, record filtering, transaction and incident details, workspace settings and mobile navigation passed. [Application captures](screenshots/) |
| Helm | `helm lint` and `helm template` passed. The render showed one pod, `Recreate`, a digest-pinned image, an EBS CSI StorageClass and a `ReadWriteOncePod` claim. The rebuilt environment bound the claim to an encrypted gp3 volume. |
| Terraform | Formatting and both staged roots passed local validation with the installed Terraform 1.17.2. Unsupported Terraform 1.0.11 on `PATH` was bypassed. Stage 2 reported undeclared-variable warnings from the retained local tfvars. No cloud deployment commands were run. |
| Diagrams | Three editable Draw.io sources opened in the diagrams.net viewer with embedded icons. Matching SVG and 2× PNG exports were checked. [Original editable architecture](https://github.com/Faiz425/FinGuard-EKS/blob/a380e11/docs/diagrams/finguard-architecture.drawio) |

## Historical private access

From the VPC, use `https://finguard.local` with the development CA trusted. The fixed public endpoints returned five synthetic transactions and a balance of $2,669.50. The upgraded console also supports private demo workspaces containing synthetic data.

For an operator outside the VPC with authorized Kubernetes access, forward the ingress service only to localhost.

```sh
kubectl port-forward -n ingress-nginx svc/ingress-nginx-controller 18443:443 --address 127.0.0.1
```

In another terminal, use an OpenSSL-based curl build. Export only the public certificate from the development CA Secret.

```sh
kubectl get secret finguard-root-ca -n cert-manager -o jsonpath='{.data.tls\.crt}' | base64 -d > finguard-root-ca.crt
curl --fail --cacert finguard-root-ca.crt --resolve finguard.local:18443:127.0.0.1 https://finguard.local:18443/health
```

On Windows, if Schannel cannot determine revocation status for the private CA, the verified Python equivalent works with the same port forward. It validates the CA and the `finguard.local` hostname.

```python
import socket, ssl, subprocess
from base64 import b64decode
from http.client import HTTPResponse

public_ca = subprocess.check_output(
    ["kubectl", "get", "secret", "finguard-root-ca", "-n", "cert-manager", "-o", r"jsonpath={.data.tls\.crt}"],
    text=True,
)
context = ssl.create_default_context(cadata=b64decode(public_ca).decode())
with socket.create_connection(("127.0.0.1", 18443), timeout=10) as connection:
    with context.wrap_socket(connection, server_hostname="finguard.local") as tls:
        tls.sendall(b"GET /health HTTP/1.1\r\nHost: finguard.local\r\nConnection: close\r\n\r\n")
        response = HTTPResponse(tls)
        response.begin()
        print(response.status, response.read().decode())
```

## Historical Windows connectivity and localhost checks

The Windows client was confirmed as kubectl v1.32.0. The local AWS session authenticated as an IAM user. The successful GitHub Actions job used OIDC and a separate temporary kubeconfig on the Windows runner. The interactive kubeconfig matched the live EKS endpoint and CA, and the current egress IP matched the EKS allowlist.

Direct hostname- and CA-verified HTTPS returned HTTP 200 for four requests to each IPv4 and IPv6 DNS answer. Kubectl still timed out on both IPv4 addresses and in separate HTTP/2 and Go TLS preference tests. The standard kubectl configuration subsequently passed six consecutive authenticated API requests after one timeout. A matching Ubuntu kubectl v1.32.0 also passed five consecutive authenticated requests in a temporary, checksum-verified test. The Windows fault was intermittent and the component causing it was not identified. Session Manager had no existing managed instance available to tunnel through.

The [localhost access script](../scripts/access-finguard.ps1) verified all four endpoints together on IPv4 loopback. FinGuard returned HTTP 200 for health and showed five synthetic transactions and a balance of $2,669.50. Prometheus returned node CPU, memory, node, pod, namespace and application series. The Grafana admin credential authenticated and all five dashboards returned live panel data. Argo CD returned HTTP 200 with its certificate and hostname verified, and its admin credential authenticated. The script returned a secure PowerShell credential object for each service. Neither password was logged. A duplicate launch was rejected, the supervisor recovered an interrupted Prometheus forward, and shutdown freed all four ports. The normal session was then restarted and all four listeners were confirmed on 127.0.0.1.

From inside EKS, the private hostname resolved to the internal load balancer and CA-validated HTTPS returned HTTP 200 at the dashboard, health, balance and transactions endpoints. The two EKS workers and the application certificate and issuer were Ready. The five Helm release records were deployed. Route 53 contained both the intended private A alias and its ExternalDNS TXT ownership record. The versioned S3 state timestamps still matched the successful apply runs, and the recorded Stage 2 convergence plan remained current.

Windows denied the write to the machine certificate store and canceled the administrator launch. Run this in an **Administrator PowerShell** to trust only the exported Argo CD server leaf in Trusted People.

```powershell
certutil -addstore TrustedPeople "$env:TEMP\finguard-argocd-F532C4844A0F80759F36F50D67D9BD220C420DEF.cer"
```

Chromium recognises self-signed server certificates in the machine Trusted People store as leaf certificates. [Chromium Windows trust documentation](https://chromium.googlesource.com/chromium/src/net/%2B/HEAD/data/ssl/chrome_root_store/faq.md).

## Future deployment and regression checks

1. Use the existing S3 bootstrap and GitHub OIDC roles. Pipeline 1 uses Terraform 1.15.7. Stage 1 requires the approved EKS API CIDRs.
2. Set the GitHub `dev` environment's Grafana credential. The Windows runner uses Git for Windows Bash, AWS CLI and jq. On initial setup, run Stage 2 `bootstrap` to install CRDs before planning custom resources.
3. Register the private GitHub read-only deploy key in Argo CD under the repository URL `git@github.com:Faiz425/FinGuard-EKS.git`. Pass the private key to Kubernetes through a secured local file or secret manager.
4. Run Stage 2 `plan` and `apply`, then run Pipeline 2 on `main`. Terraform owns the platform releases and the Argo CD Application. Argo CD owns the workload resources in `finguard`.

```sh
kubectl get nodes
helm list -A
kubectl get application finguard -n argocd
kubectl rollout status deployment/finguard -n finguard
kubectl get ingress finguard -n finguard
kubectl get certificate -A
kubectl get servicemonitor -n finguard
```

Use `kubectl port-forward -n monitoring svc/kube-prometheus-stack-grafana 3000:80` for Grafana. Capture the cluster overview, node, pod, namespace and FinGuard panels. Query Prometheus directly using `kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090`.

## Troubleshooting and recovery

| Symptom | Cause and repair | Verification |
| --- | --- | --- |
| Terraform rejected the ECR variable schema and the CA inputs were inconsistent | The default Windows executable was Terraform 1.0.11. Selected 1.15.7 and made `aws_eks_cluster` the source for endpoint and CA. Providers decode the AWS CA once. | Both staged roots validate. Older ignored tfvars can still report warnings about obsolete inputs. The AWS CA matched kubeconfig and an authenticated, certificate-verified request returned HTTP 200. Three consecutive API requests succeeded. |
| Bootstrap timed out or attempted to create service accounts too early | Terraform lacked namespace dependencies. Added them and ran the Kubernetes changes serially when Windows reported handshake timeouts. Prometheus was corrected to use the chart-compatible operator and certificate hook with TLS enabled. | Five deployed Helm releases and live metrics. |
| Terraform reported an existing lock and wanted to create live objects | An interrupted process left the lock and some objects never reached remote state. Verified that the lock had no running owner, unlocked that exact ID, and imported ten live objects. | Versioned S3 state preserved. Full apply succeeded and the subsequent full plan reported no changes. |
| Argo CD reported authentication required | The GitHub API confirmed the repository was private. Configured a read-only deploy key and the application chart source path. | Synced and Healthy. |
| FinGuard had no replicas | The app chart named a ServiceAccount without rendering it. Added the ServiceAccount and a bounded writable runtime volume. Kept fixed dev replicas while the Kubernetes resource metrics API is absent. | That earlier two-replica rollout verified the Service, Ingress and app endpoints. The final EBS-backed chart ran one replica. |
| Pipeline jobs failed on Windows or lacked permissions | WSL Bash received Windows script paths and PowerShell policy blocked the launcher. Selected Git for Windows Bash through CMD. Scoped the Kubernetes verification to the resources the deploy role can read and added specific AWS refresh permissions. | See the workflow runs in the evidence table. |
| Grafana files were present but the API could not find custom dashboards | ConfigMaps wrapped the dashboard JSON in the HTTP API request envelope. File provisioning expects the dashboard model itself. Corrected the model and updated queries to use live series and labels. | The Stage 2 CI apply updated all five ConfigMaps. Grafana loaded all five dashboards and each checked panel returned live data. |

The deployment used a private NLB, private DNS and an internal CA. Community ingress-nginx is retired. [Kubernetes retirement notice](https://kubernetes.io/blog/2026/03/30/kubernetes-v1-36-sneak-peek/).
