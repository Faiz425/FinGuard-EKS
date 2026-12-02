configs:
  cm:
    application.instanceLabelKey: argocd.argoproj.io/instance
  rbac:
    policy.default: role:readonly

server:
  service:
    type: ClusterIP
  resources:
    limits:
      cpu: 500m
      memory: 512Mi
    requests:
      cpu: 100m
      memory: 256Mi
  image:
    repository: quay.io/argoproj/argocd
    tag: v2.12.5
  ingress:
    enabled: false

repoServer:
  resources:
    limits:
      cpu: 500m
      memory: 256Mi
    requests:
      cpu: 100m
      memory: 128Mi
  image:
    repository: quay.io/argoproj/argocd
    tag: v2.12.5

controller:
  resources:
    limits:
      cpu: 1000m
      memory: 1Gi
    requests:
      cpu: 200m
      memory: 256Mi
  image:
    repository: quay.io/argoproj/argocd
    tag: v2.12.5

redis:
  enabled: true
  image:
    repository: docker.io/redis
    tag: 7.2.5-alpine

dex:
  enabled: false

notifications:
  enabled: false
