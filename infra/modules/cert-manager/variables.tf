variable "namespace" {
  description = "cert-manager namespace."
  type        = string
  default     = "cert-manager"
}

variable "chart_version" {
  description = "Pinned cert-manager Helm chart version."
  type        = string
}
