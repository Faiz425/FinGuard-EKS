server:
  service:
    type: ClusterIP
  insecure: true
  ingress:
    enabled: false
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
applicationController:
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
  ha:
    enabled: false
  image:
    repository: docker.io/redis
    tag: 7.2.5-alpine
dex:
  enabled: false
notifications:
  enabled: false
# configs section removed to avoid ConfigMap unmarshal issues
# ConfigMaps will be created as separate kubernetes_manifest resources