# FinGuard evidence inventory

> Historical record of the original NGINX-based project. The Envoy Gateway migration is documented in the current project README.

Evidence review for the temporary EKS environment on 3 December 2026. The verified cluster was `finguard-dev` in `eu-west-2` and was ACTIVE during collection. Application data in the screenshots is fictional. The workstation used loopback port forwards to the EKS services.

## Application on EKS

| Evidence | What it demonstrates | Limitation |
| --- | --- | --- |
| [Homepage](application/eks-homepage.png) | Security overview, synthetic payments, severity distribution and recent activity | [Full browser window](application/eks-homepage-browser.png) |
| [Financial fraud dashboard](application/eks-fraud-dashboard.png) | Fraud exposure and a newly flagged payment | [Full browser window](application/eks-fraud-dashboard-browser.png) |
| [Completed simulation](application/eks-completed-simulation.png) | Fictional authorised push payment scenario and the resulting assessment history | [Full browser window](application/eks-completed-simulation-browser.png) |
| [Risk assessment](application/eks-risk-assessment.png) | A generated payment, risk score, rule contributions and linked incident | [Full browser window](application/eks-risk-assessment-browser.png) |
| [Saved workspace](application/eks-saved-workspace.png) | The demo workspace audit trail after retrieving the same simulation on reload | [Full browser window](application/eks-saved-workspace-browser.png). Recovery through a pod replacement remains untested. |
| [Liveness response](application/eks-health.png), [readiness response](application/eks-ready.png) | HTTPS application health and SQLite-backed readiness | Page captures and [CA-verified response record](infrastructure/live-application-and-monitoring.txt) |

## Infrastructure, GitOps and CI/CD

| Evidence | What it demonstrates | Limitation |
| --- | --- | --- |
| [EKS cluster and nodes](infrastructure/eks-cluster-and-nodes.png) | Historical AWS CLI and kubectl output for the development cluster, managed node group and two Ready workers | Terminal capture |
| [AWS and Kubernetes output](infrastructure/aws-eks-live-verification.txt) | Internal NLB, private hosted zone, ExternalDNS alias and TXT record, ECR, cert-manager, NGINX Ingress and bound EBS workspace | Command output. Public worker addresses were omitted. |
| [Argo CD overview](gitops/applications-overview.png), [browser window](gitops/applications-overview-browser.png) | Synced and Healthy application with private Git repository and chart path | The local Argo CD endpoint uses its own self-signed certificate. The browser warning is visible. |
| [Argo CD resource tree](gitops/finguard-resource-tree.png), [browser window](gitops/finguard-resource-tree-browser.png) | Application reconciliation and live Kubernetes resources | [Git revision, image digest and probes](infrastructure/aws-eks-live-verification.txt) |
| [GitHub Actions jobs](pipelines/WORKFLOW-RUNS.md) | Successful Stage 1 apply, Stage 2 bootstrap and apply, and Pipeline 2 tests, scans, build, signing, GitOps update and post-deployment verification | GitHub records and [browser captures](pipelines/WORKFLOW-RUNS.md#browser-captures). Private run pages require repository access. |

## Monitoring

| Evidence | What it demonstrates | Limitation |
| --- | --- | --- |
| [Grafana cluster overview](monitoring/grafana/cluster-overview.png), [browser window](monitoring/grafana/cluster-overview-browser.png) | Live CPU, memory, namespace pod counts and Ready-node count | The unschedulable-pods panel displayed No data |
| [Grafana node resources](monitoring/grafana/node-resources.png), [browser window](monitoring/grafana/node-resources-browser.png) | Per-node CPU and memory charts, disk and network traffic | Thirty-minute development-environment window |
| [Grafana namespace resources](monitoring/grafana/namespace-resources.png), [browser window](monitoring/grafana/namespace-resources-browser.png) | Namespace CPU, memory and pod counts | The namespace network panel displayed No data |
| [Grafana pod resources](monitoring/grafana/pod-resources.png), [browser window](monitoring/grafana/pod-resources-browser.png) | Live pod CPU and memory, pod restarts and pod phase distribution | The FinGuard-specific resource views are on the application dashboard |
| [Grafana FinGuard application](monitoring/grafana/finguard-app.png), [browser window](monitoring/grafana/finguard-app-browser.png) | HTTP request rate and latency, active pods, and FinGuard pod CPU and memory | Thirty-minute development-environment window |
| [Prometheus targets](monitoring/prometheus/targets.png), [browser window](monitoring/prometheus/targets-browser.png) | The FinGuard ServiceMonitor target returned UP | Live target status at capture time |
| [Scrape health](monitoring/prometheus/target-health.png), [browser window](monitoring/prometheus/target-health-browser.png) | The `up` query returned live scrape-health series | Healthy targets overlap at 1 |
| [Active transactions](monitoring/prometheus/active-transactions.png), [browser window](monitoring/prometheus/active-transactions-browser.png) | The FinGuard transaction gauge was scraped | Synthetic fixture |
| [Account balance](monitoring/prometheus/account-balance.png), [browser window](monitoring/prometheus/account-balance-browser.png) | The FinGuard balance gauge was scraped | Synthetic fixture |
| [HTTP request rate](monitoring/prometheus/http-request-rate.png), [browser window](monitoring/prometheus/http-request-rate-browser.png) | The request counter returned a changing five-minute rate | Development-environment traffic |
| [Node CPU](monitoring/prometheus/node-cpu.png), [browser window](monitoring/prometheus/node-cpu-browser.png) | Two node series from the idle CPU counter | Thirty-minute development-environment window |
| [Node memory](monitoring/prometheus/node-memory.png), [browser window](monitoring/prometheus/node-memory-browser.png) | Two node series from available and total memory | Thirty-minute development-environment window |
| [Live monitoring record](infrastructure/live-application-and-monitoring.txt) | Target health, two FinGuard fixture metrics, HTTP request rate, node CPU and node memory | The account balance and transaction count are fixture gauges |

## Standalone local console

These earlier browser captures use a local SQLite workspace. The EKS captures above document the earlier cloud deployment.

| Evidence | Application functionality |
| --- | --- |
| [finguard-overview.png](finguard-overview.png) | Overview and risk distribution |
| [fraud-intelligence.png](fraud-intelligence.png) | Fraud filters and findings |
| [transaction-investigation.png](transaction-investigation.png) | Risk-rule weights and decision controls |
| [threat-detection.png](threat-detection.png) | Synthetic alerts and telemetry |
| [incident-response.png](incident-response.png) | Incident details, assignment and statuses |
| [simulation-lab.png](simulation-lab.png) | Scenario library and run history |
| [security-analytics.png](security-analytics.png) | Windowed security trends and risk summaries |
| [workspace-registration.png](workspace-registration.png) | Registration before the passphrase is entered |
| [workspace-management.png](workspace-management.png) | Signed-in workspace identity and settings |

## Deployment status

FinGuard was deployed and verified on EKS. The temporary environment was decommissioned after evidence capture and both staged Terraform states were emptied. The EKS browser, monitoring and command captures record the deployment while it was running. The [standalone launcher](../../README.md#run-and-verify-locally) still runs the local demo.
