# GitHub Actions OIDC bootstrap

This Terraform root owns the GitHub OIDC provider and the five delivery roles for `finguard-dev`. The staged deployment consumes these roles. [FinGuard AWS runbook](../../docs/DEPLOYMENT.md)

## Bootstrap order

1. Use `infra/bootstrap` to establish the versioned S3 backend in the approved account. This bootstrap stores state at `bootstrap-github-actions/terraform.tfstate` and uses native S3 locking.
2. In GitHub, configure the `dev` environment with required reviewers and a deployment branch rule restricting it to `main`. The IAM trust pins the repository's immutable owner and repository IDs. Verify that the repository's GitHub OIDC subject format matches the configured subject before deploying or reusing these roles in a fork.
3. From this directory, initialise Terraform and review the bootstrap plan using authorised IAM administrator credentials. If the account already has the GitHub OIDC provider or matching IAM roles, check state and import or reuse the existing identities as appropriate.

## Role access

| Role suffix | OIDC subject | Access |
| --- | --- | --- |
| `tf-plan` | `environment:dev` | Stage 1 read-only cloud planning and state locks. |
| `tf-apply` | `environment:dev` | Protected AWS changes and Stage 2 Kubernetes platform administration. Stage 2 plan uses this role because Helm must read its release Secrets. |
| `tf-destroy` | `environment:dev` | Protected stack teardown. |
| `ecr-push` | `environment:dev` | Publish FinGuard images, signatures and attestations to the application repository. |
| `eks-deploy` | `environment:dev` | Describe the EKS cluster and authenticate as the read-only release-verifier group. The existing IAM role name is retained for compatibility. |

All roles require the `sts.amazonaws.com` audience. Pull requests and normal main-branch pushes run validation without assuming an AWS role. AWS jobs require a manual dispatch from `main`, the explicit `authorize_cloud_access` input and the configured `dev` environment protections. The application rollout also requires a manual Argo CD sync of the reviewed Git revision.
