configs:
  cm:
    application.instanceLabelKey: argocd.argoproj.io/instance
    url: https://argocd.finguard.local
    resource.customizations.health.gateway.networking.k8s.io_HTTPRoute: |
      local health = {status = "Progressing", message = "Waiting for route attachment"}
      for _, parent in ipairs((obj.status or {}).parents or {}) do
        if parent.controllerName == "gateway.envoyproxy.io/gatewayclass-controller" then
          local accepted, resolved = false, false
          for _, condition in ipairs(parent.conditions or {}) do
            if condition.observedGeneration == obj.metadata.generation then
              if condition.status == "False" and
                  (condition.type == "Accepted" or condition.type == "ResolvedRefs") then
                return {status = "Degraded", message = condition.message or condition.reason}
              end
              accepted = accepted or (condition.type == "Accepted" and condition.status == "True")
              resolved = resolved or (condition.type == "ResolvedRefs" and condition.status == "True")
            end
          end
          if accepted and resolved then
            return {status = "Healthy", message = "Route accepted and backend references resolved"}
          end
        end
      end
      return health
  params:
    server.insecure: "true"
  rbac:
    policy.default: role:authenticated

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

controller:
  resources:
    limits:
      cpu: 1000m
      memory: 1Gi
    requests:
      cpu: 200m
      memory: 256Mi

redis:
  enabled: true

applicationSet:
  enabled: false

dex:
  enabled: false

notifications:
  enabled: false
