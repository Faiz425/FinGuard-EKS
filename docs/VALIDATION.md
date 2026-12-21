# FinGuard migration validation

The Envoy Gateway migration was verified on 21 December 2026 on `kind-finguard-envoy-final`, running Kubernetes v1.36.4 with kind v0.33.0 and Helm v4.1.4. The [original EKS deployment evidence](screenshots/INDEX.md) covers the earlier platform.

| Check | Result |
| --- | --- |
| FinGuard regression suite | All 12 tests passed in the built container. |
| Gateway and TLS | GatewayClass accepted, Gateway programmed, five HTTPRoutes accepted with resolved references, and four certificates ready. All four hostnames returned HTTP 308 and CA-verified HTTPS 200. |
| Application durability | Health, readiness and fixture APIs passed. The Secure session and saved simulation survived a pod replacement. |
| Release permissions | The verifier could read the named Application, Deployment, Gateway and HTTPRoute. Secret listing and deployment modification were denied. |
| Observability | Prometheus scraped FinGuard, the Envoy controller and the Envoy proxy. The request counter and latency histogram returned time series. Grafana's routed health endpoint returned HTTP 200. |
| Argo CD | A temporary Git repository inside kind served two commits. Argo CD reported both revisions as `Synced` and `Healthy` and rolled out the changed pod template from the second revision. That run used the migration's earlier auto-sync policy. The final manual release gate was validated by reviewing the workflow conditions and the Terraform Application configuration. |
| Terraform and Kubernetes configuration | Terraform 1.15.7 formatted and validated all four roots with the remote backend disabled. Both charts passed strict Helm lint with their EKS and kind values. Both EKS chart renders passed server-side dry runs on kind. |
| Workflow and security checks | actionlint passed. Checkov 3.4.15 found no failures across 306 Terraform checks and 126 rendered Kubernetes checks. Terraform had 20 documented skips. Trivy 0.74.0 found no High or Critical findings under the workflow's fix-availability policy, using the 21 December vulnerability database. |

The final audit reran the published smoke test on a fresh `kind-finguard-portfolio-audit` cluster and repeated the server-side dry runs for both EKS chart renders. The 12 application tests passed in the locally built Python 3.12 container. The repository and image scans also passed with the current workflow's Trivy 0.77.0 and the 21 December 2026 vulnerability database.

## Reproduce the local checks

Install Docker with Linux containers, kind, Helm, kubectl, Python 3.12+ and Bash. On Windows, Git Bash can use the Windows versions of these tools. Run from the repository root.

```bash
bash scripts/deploy-kind.sh finguard
```

The script builds FinGuard locally and loads it into Kubernetes. It installs Envoy Gateway and its Gateway API CRDs, cert-manager, Argo CD, kube-prometheus-stack, the Gateway chart and the application chart. It keeps its kubeconfig under `.finguard/kind/finguard/` and checks that the loopback API port belongs to that named local Docker cluster before using kubectl or Helm.

Rerun the smoke test on the same cluster without reinstalling the charts.

```bash
python scripts/test-kind.py --cluster finguard \
  --kubeconfig .finguard/kind/finguard/kubeconfig
```

The test forwards the Envoy Service on two ephemeral loopback ports. It checks route attachment, the four hostnames, the private CA and HTTPS redirects, the verifier's read-only access, the application APIs, persistence across pod replacement and Envoy metrics in Prometheus.

To remove the demo cluster and its test data, pass its dedicated kubeconfig to kind.

```bash
kind delete cluster --name finguard --kubeconfig .finguard/kind/finguard/kubeconfig
```

## Scope of the local test

The kind overlay uses a `ClusterIP` Envoy Service, kind's local provisioner and a separate test CA. The internal NLB, Route 53 aliases, IRSA, GitHub OIDC, AWS VPC CNI NetworkPolicy enforcement and encrypted EBS attachment still need validation in an authorised AWS environment. GitHub Actions and the ECR signing and publishing jobs were reviewed locally. No AWS CLI commands, credential access, Terraform plan, apply or destroy, or GitHub Actions runs were performed for this migration validation. [AWS verification checklist](DEPLOYMENT.md#verify-on-aws)
