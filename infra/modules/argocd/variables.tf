variable "project_name" {
  description = "Project name for resource naming"
  type        = string
  default     = "finguard"
}

variable "namespace" {
  description = "Kubernetes namespace for ArgoCD"
  type        = string
  default     = "argocd"
}

variable "chart_version" {
  description = "ArgoCD Helm chart version"
  type        = string
}

variable "repo_url" {
  description = "Git repository URL for ArgoCD applications"
  type        = string
}

variable "repo_path" {
  description = "Path in the repository to the FinGuard Helm chart."
  type        = string
  default     = "deploy/helm/finguard"
}


variable "git_revision" {
  description = "Git branch or revision tracked by the FinGuard Application."
  type        = string
  default     = "main"
}
