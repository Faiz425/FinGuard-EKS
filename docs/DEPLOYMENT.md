# Deploy FinGuard on EKS

This guide records how FinGuard was deployed in `eu-west-2`. The temporary environment was decommissioned after verification. To try the current demo, use the [standalone launcher](../README.md#running-locally). The configuration targets the project AWS account and state bucket. When deploying to a different account, review the backend bucket names, GitHub repository and OIDC trust, IAM role references, and EKS API allowlist together.

## Prerequisites

- AWS CLI credentials for the operator and permission to bootstrap S3 and IAM. Use Terraform 1.15.7 to match Pipeline 1.
- A private GitHub repository and the `dev` GitHub environment with `GRAFANA_ADMIN_PASSWORD` set as an environment secret. The workflows obtain AWS credentials through OIDC.
- A dedicated Windows self-hosted runner with Git for Windows Bash, AWS CLI, jq, and network access to the restricted EKS API. Give the operator and runner approved egress CIDRs. Use kubectl and Helm for verification.
- A repository-scoped read-only GitHub deploy key for Argo CD. Keep the private key in an approved local secret store until configuring the Argo CD repository connection.

## Bring up the platform

1. **Bootstrap the state bucket.** Use the [S3 bootstrap root](../infra/bootstrap/) with the operator credentials. Review the plan before applying. It enables versioning, default encryption and blocked public access.
2. **Bootstrap the workflow identities.** Confirm the IAM OIDC provider for `token.actions.githubusercontent.com` exists in the target account. The [GitHub bootstrap root](../infra/bootstrap-github-actions/) looks it up by ARN, then configures the roles for Terraform, ECR publishing and EKS verification. Use its S3 backend and review the trust policies and plan before applying.
3. **Provision Stage 1.** Dispatch [Pipeline 1](../.github/workflows/pipeline1-terraform.yaml) on `main` with stage `stage1-aws` and action `plan`. Provide the approved EKS API CIDRs via `cluster_public_access_cidrs`. Review the plan, then dispatch `apply` with the same inputs. Stage 1 creates the VPC, EKS, workers, registry, network endpoints and IAM dependencies.
4. **Install Stage 2.** Confirm the cluster and nodes are ready. Dispatch `stage2-k8s` with `bootstrap` to install the platform Helm releases and CRDs. Run `plan`, review the result, then dispatch `apply`. The workflow generates inputs from Stage 1 outputs, and providers read the live EKS endpoint and CA.
5. **Connect the private repository.** Register the deploy key's public half in GitHub with write access disabled. Configure the matching private half as Argo CD's SSH repository credential for `git@github.com:Faiz425/FinGuard-EKS.git`. Confirm the FinGuard Application points to `main` and `deploy/helm/finguard`. Stage 2 owns the platform releases and the Argo CD Application. Argo CD owns the FinGuard workload.
6. **Release the application.** Run [Pipeline 2](../.github/workflows/pipeline2-security-docker-k8s.yaml) on `main`. It promotes a scanned and signed image digest by committing to Helm values. Argo CD reconciles that commit. The Windows verification job checks the result.

## Verify and access the deployment

Use a kubeconfig for `finguard-dev` and an AWS identity with the required EKS and Kubernetes read permissions.

```sh
kubectl config current-context
kubectl get nodes
helm list -A
kubectl get application finguard -n argocd
kubectl rollout status deployment/finguard -n finguard
kubectl get ingress,pvc,servicemonitor -n finguard
kubectl get certificate -A
kubectl get clusterissuer
```

From an authorised VPC client, resolve `finguard.local` through the private hosted zone and connect to the internal NLB. From a laptop, map `finguard.local` to `127.0.0.1` in the local hosts file and use the ingress port forward below. Access the page at `https://finguard.local:8444` with the verified public certificate of the development CA trusted locally. Check `/health` and `/ready` through the same connection. The loopback path uses the EKS API and skips private Route 53 resolution and the NLB.

```sh
kubectl port-forward -n ingress-nginx svc/ingress-nginx-controller 8444:443 --address 127.0.0.1
```

The [architecture guide](ARCHITECTURE.md) explains ownership and networking. The [evidence index](screenshots/INDEX.md) and [verification record](ASSESSMENT.md) cover deployment checks and known limitations.

## Retire the environment

Review the saved evidence and secure a state backup before decommissioning. Retire the workload and Stage 2 while the EKS API remains reachable, then retire Stage 1. Verify the internal NLB, Route 53 records and retained EBS workspace volume are accounted for. Keep the S3 state backend until all dependent resources are removed and AWS cleanup has been verified.
