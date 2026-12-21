locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # OIDC provider ARN from managed resource
  oidc_provider_arn = aws_iam_openid_connect_provider.eks.arn

  # Service account namespaces and names
  service_accounts = {
    external_dns             = { namespace = "external-dns", name = "external-dns" }
    ebs_csi_driver           = { namespace = "kube-system", name = "ebs-csi-controller-sa" }
    vpc_cni                  = { namespace = "kube-system", name = "aws-node" }
    load_balancer_controller = { namespace = "kube-system", name = "aws-load-balancer-controller" }
  }

  # GitHub Actions role names (managed by bootstrap, not this module)
  github_actions_role_names = {
    tf_plan    = "${var.project_name}-${var.environment}-github-actions-tf-plan"
    tf_apply   = "${var.project_name}-${var.environment}-github-actions-tf-apply"
    tf_destroy = "${var.project_name}-${var.environment}-github-actions-tf-destroy"
    ecr_push   = "${var.project_name}-${var.environment}-github-actions-ecr-push"
    eks_deploy = "${var.project_name}-${var.environment}-github-actions-eks-deploy"
  }
}

data "aws_caller_identity" "current" {}

# ─── EKS OIDC Provider (managed by this module) ───
# Creates/manages the IAM OIDC provider for the EKS cluster's issuer URL.
# This ensures the provider exists before IRSA roles reference it.
# The old provider (558017B9E2330CE91EF0A15E559CBA6C) is left untouched.
resource "aws_iam_openid_connect_provider" "eks" {
  url             = var.cluster_oidc_issuer_url
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = ["9e99a48a9960b14926bb7f3b02e22da2b0ab7280"] # Amazon EKS OIDC thumbprint (AWS managed)
  tags            = local.common_tags
}

# ─── GitHub Actions Roles (read-only, managed by bootstrap) ───
data "aws_iam_role" "github_actions_tf_plan" {
  name = local.github_actions_role_names.tf_plan
}

data "aws_iam_role" "github_actions_tf_apply" {
  name = local.github_actions_role_names.tf_apply
}

data "aws_iam_role" "github_actions_tf_destroy" {
  name = local.github_actions_role_names.tf_destroy
}

data "aws_iam_role" "github_actions_ecr_push" {
  name = local.github_actions_role_names.ecr_push
}

data "aws_iam_role" "github_actions_eks_deploy" {
  name = local.github_actions_role_names.eks_deploy
}

data "aws_iam_policy_document" "irsa_trust" {
  for_each = local.service_accounts

  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "${replace(var.cluster_oidc_issuer_url, "https://", "")}:sub"
      values   = ["system:serviceaccount:${each.value.namespace}:${each.value.name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${replace(var.cluster_oidc_issuer_url, "https://", "")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# ─── IAM Roles (one per service account) ───
resource "aws_iam_role" "irsa" {
  for_each = local.service_accounts

  # Preserve the existing EBS CSI role name to avoid an unnecessary IAM replacement.
  name               = "${var.project_name}-${var.environment}-${each.key == "ebs_csi_driver" ? "ebs-csi-driver" : each.key}"
  description        = "IRSA role for ${each.key} (${each.value.namespace}:${each.value.name})"
  assume_role_policy = data.aws_iam_policy_document.irsa_trust[each.key].json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "ebs_csi_driver" {
  role       = aws_iam_role.irsa["ebs_csi_driver"].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

resource "aws_iam_role_policy_attachment" "vpc_cni" {
  role       = aws_iam_role.irsa["vpc_cni"].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

# Official controller policy for the pinned Helm chart appVersion.
resource "aws_iam_role_policy" "load_balancer_controller" {
  # checkov:skip=CKV_AWS_355:Upstream controller policy requires AWS discovery and tag-scoped reconciliation.
  # checkov:skip=CKV_AWS_290:Upstream controller policy scopes writes using ARNs and tags where supported.
  role   = aws_iam_role.irsa["load_balancer_controller"].name
  policy = file("${path.module}/aws-load-balancer-controller-v3.8.0.json")
}
