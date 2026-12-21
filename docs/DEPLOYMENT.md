# FinGuard AWS runbook

The Envoy Gateway AWS rollout is pending. These steps are for a separately authorised deployment. The original evidence describes the decommissioned NGINX-based deployment.

## Prerequisites

- Terraform 1.15.7, AWS CLI v2, kubectl 1.36, Helm and Bash with jq. The repository’s defaults refer to the original account, `eu-west-2`, state bucket and ECR registry. Review these references, the GitHub repository and the OIDC subject settings before using another account or fork.
- Verify the state bucket and GitHub OIDC roles in `infra/bootstrap` and `infra/bootstrap-github-actions`. Follow the [GitHub OIDC bootstrap guide](../infra/bootstrap-github-actions/README.md). Configure the GitHub `dev` environment with required reviewers and main-branch restrictions. Give the trusted self-hosted Windows runner a current Actions runner, Git Bash, AWS CLI, kubectl, jq and access to the EKS API. Keep untrusted PR jobs on GitHub-hosted runners.
- For any AWS workflow operation, dispatch it manually from `main`, select the stage or operation, and enable `authorize_cloud_access`. The `dev` environment provides the configured reviewer checks before a cloud job starts.
- Decide how clients will reach the VPC and resolve the private hosted zone. The repository assumes that connectivity already exists. The NLB preserves client IPs and permits `10.0.0.0/16` by default. Review `proxy.loadBalancerSourceRanges` in the EKS Helm values if authorised clients use another CIDR.

## Deploy in two stages

1. Initialise, plan and apply **Stage 1** in `infra/envs/dev/stage1-aws`. Set `cluster_public_access_cidrs` to `[]` for private-only API access or use the authorised operator and runner IPv4 CIDRs. Use `operator_role_arn` when an IAM operator needs direct platform access. For workflow runs, set the repository variable `EKS_OPERATOR_ROLE_ARN` before planning. Inspect that the plan preserves the expected cluster, VPC and ECR identities. The GitHub workflow supports Stage 1 `plan` and `apply` on main. It rejects a plan containing deletes, so review an existing-environment migration separately.
2. Generate Stage 2 inputs from Stage 1 outputs, then initialise Stage 2. Run from the repository root. Authenticate as a platform operator or use the protected Stage 2 workflow on main.

   ```bash
   bash .github/scripts/generate-stage2-tfvars.sh dev "$PWD/infra/envs/dev/stage2-k8s/terraform.tfvars.json"
   export KUBECONFIG="$PWD/.kube/finguard-eks"
   mkdir -p .kube
   aws eks update-kubeconfig --name finguard-dev --region eu-west-2
   terraform -chdir=infra/envs/dev/stage2-k8s init
   ```

3. On a fresh cluster, use the Stage 2 `bootstrap` workflow action or the equivalent targeted apply below. Helm waits for the chart workloads. The second Terraform plan can then discover the cert-manager and Argo CD CRDs.

   ```bash
   terraform -chdir=infra/envs/dev/stage2-k8s apply \
     -target=module.argocd.helm_release.argocd \
     -target=module.cert_manager.helm_release.cert_manager \
     -target=module.monitoring.kubernetes_namespace.monitoring \
     -var-file=terraform.tfvars.json
   ```

4. Create `monitoring/finguard-grafana-admin` with `admin-user` and `admin-password` from your approved credential store. With your operator kubeconfig active, the following Bash example reads the password without echoing it and streams it into the Secret.

   ```bash
   set -o pipefail
   read -rsp 'Grafana admin password: ' grafana_password
   printf '\n'
   printf '%s' "$grafana_password" | python -c 'import json, sys; print(json.dumps({"apiVersion":"v1","kind":"Secret","metadata":{"name":"finguard-grafana-admin"},"stringData":{"admin-user":"admin","admin-password":sys.stdin.read()}}))' \
     | kubectl -n monitoring create -f -
   unset grafana_password
   ```

   For a private repository, register a read-only credential with Argo CD and use the corresponding `gitops_repo_url`. The default is the public HTTPS repository. Keep credentials out of Helm values and Terraform inputs.

5. Run the full Stage 2 plan and inspect it before applying. The platform Gateway release depends on the Envoy and cert-manager controllers, the AWS LBC and the backend releases. The FinGuard workload is deployed separately through the release process below.

## Release FinGuard

1. Dispatch **FinGuard CI and GitOps delivery** on `main` with operation `publish` and `authorize_cloud_access` enabled after ECR and Argo CD exist. The job publishes the scanned image, verifies its signature, and records the image digest and GitOps commit in the job summary. Allow the Actions identity to commit the digest to `main` under the branch rules, or land the same digest through the approved GitOps change process. The historical digest may be absent from a fresh registry.
2. Review the chart and digest at the release commit. Sync that full Git revision manually in the Argo CD UI or with `argocd app sync finguard --revision <full-commit-sha>` from an authorised client. Argo CD compares `main` with EKS while automated sync remains disabled. Review any suggested prune operations before approving them.
3. Dispatch the `verify` operation on `main` with `authorize_cloud_access` enabled and that same commit in `release_revision`. The verification job uses read-only Kubernetes access and checks the completed manual sync, live image, deployment availability and route status.

## Verify on AWS

```bash
kubectl get gatewayclass
kubectl get gateway,httproute,certificate -A
kubectl -n envoy-gateway-system get service -l gateway.envoyproxy.io/owning-gateway-name=finguard
kubectl -n finguard get deployment,pvc
kubectl -n argocd get application finguard
```

- Verify the Gateway `Programmed` condition, each route’s `Accepted` and `ResolvedRefs` conditions, each certificate and the GitOps revision. Confirm the proxy Service has an NLB hostname, that the NLB is internal with IP targets in the intended private subnets and that its target groups are healthy. Verify that the frontend security group permits the intended client CIDRs and that targets receive the client IP. [AWS load balancer access control](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/service/annotations/#access-control)
- Check that the private hosted zone publishes all four aliases, including the apex, and its TXT ownership records. Verify DNS and reachability from a VPC-connected client. Check for conflicts with mDNS resolution of the `.local` suffix on the client.
- Export only the public private-CA certificate and use it to verify the four HTTPS endpoints. The value below is the CA certificate, while its private key remains in Kubernetes.

  ```bash
  kubectl -n cert-manager get secret finguard-root-ca -o 'jsonpath={.data.tls\.crt}' | base64 -d > .kube/finguard-ca.pem
  curl --fail --cacert .kube/finguard-ca.pem https://finguard.local/ready
  ```

- Check the CloudWatch EKS logs, IRSA roles and GitHub OIDC assumptions. Check that the application PVC is bound to encrypted gp3 and a replacement pod can remount it in the same AZ. Verify policy enforcement with an authorised Envoy request and a denied request from an unapproved pod. Confirm healthy FinGuard and Envoy scrape targets.
- Use Argo CD UI or `argocd login argocd.finguard.local --grpc-web` from the private client. Change the initial Argo CD admin password after first use. Treat the private Prometheus endpoint as operator-only network access.

## Migrate an existing NGINX environment

Back up the Terraform states, the SQLite workspace and the CA certificate before changes. Review the AWS Kubernetes and Helm upgrade notes and advance the existing control plane **one minor version at a time**. Keep existing nodes while validating the new private AL2023 group, including EBS availability-zone coverage. The first replacement uses a different node group name so Terraform can create the group before removing the old one.

If an existing Argo CD Application tracks `main`, confirm that its automated sync is disabled before merging migration manifests. A live Application retains its current settings until an authorised operator changes it or applies the Stage 2 configuration.

Use a temporary reviewed configuration that keeps the old controller and four Ingresses through pre-cutover checks. Test the new NLB directly with the four HTTPS hostnames and verify targets and TLS before moving ExternalDNS to the Gateway source. Change DNS ownership once, wait for resolution and traffic, then remove the old ingress release. Expect an interruption if the controllers cannot overlap. The previous digest and ingress definition in Git provide rollback inputs. Verify state addresses, any Argo CD upgrade steps and the old TLS Secrets before a live cutover. [EKS version lifecycle](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html) · [Argo CD upgrade guide](https://argo-cd.readthedocs.io/en/stable/operator-manual/upgrading/)

## Teardown

1. Stop cloud delivery and save any workspace required later. Delete the stage-owned Gateway while the Envoy and AWS controllers are running. Wait for its proxy LoadBalancer Service and NLB to disappear. Check target groups and finalizers before removing the controllers.
2. Destroy Stage 2 using its state and Stage 1 outputs. Verify the dedicated private zone and Kubernetes platform resources have been removed. Destroy Stage 1 only after Stage 2 cleanup. The ECR module can delete its non-empty demo repository, so retain images separately if needed.
3. Review retained EBS volumes and snapshots, CloudWatch log groups and backups, the NAT gateway and Elastic IP, and the remote state bucket. The `Retain` policy deliberately keeps the workspace EBS volume after PVC removal. Archive or remove retained resources after deciding what data to keep. Keep shared OIDC and state bootstrap resources if other environments use them.
