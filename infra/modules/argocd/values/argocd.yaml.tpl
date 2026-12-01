  applicationInstanceLabelKey: "argocd.argoproj.io/instance"
  server:
    service:
      type: ClusterIP
    insecure: true
    rootpath: "/argocd"
  rbac:
    default_policy: "role:readonly"
    policy_csv: "p,role:admin,applications,*,*,*,allow\np,role:admin,clusters,*,*,*,allow\np,role:admin,repositories,*,*,*,allow\np,role:admin,projects,*,*,*,allow\np,role:admin,gpgkeys,*,*,*,allow\np,role:readonly,applications,get,*,*,allow\np,role:readonly,clusters,get,*,*,allow\np,role:readonly,repositories,get,*,*,allow\np,role:readonly,projects,get,*,*,allow"
# ConfigMaps will be created as separate kubernetes_manifest resources