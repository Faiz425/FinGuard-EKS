# Let the chart manage its ConfigMaps and CRDs.
crds:
  install: true
configs:
  cm:
    application.instanceLabelKey: argocd.argoproj.io/instance
  rbac:
    policy.default: role:readonly
server:
  service:
    type: ClusterIP
