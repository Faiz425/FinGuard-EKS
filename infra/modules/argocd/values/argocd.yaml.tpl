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
configs:
  cm:
    application:
      instanceLabelKey: argocd.argoproj.io/instance
    server:
      insecure: true
      rootpath: /argocd
  rbac:
    policy:
      default: role:readonly
      csv: |
        p,role:admin,applications,*,*,*,allow
        p,role:admin,clusters,*,*,*,allow
        p,role:admin,repositories,*,*,*,allow
        p,role:admin,projects,*,*,*,allow
        p,role:admin,gpgkeys,*,*,*,allow
        p,role:readonly,applications,get,*,*,allow
        p,role:readonly,clusters,get,*,*,allow
        p,role:readonly,repositories,get,*,*,allow
        p,role:readonly,projects,get,*,*,allow