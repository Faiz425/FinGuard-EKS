crds:
  upgradeJob:
    enabled: true

# Disable global registry prefix to avoid double-prefixing image URLs
global:
  registry: ""

# Use the service accounts managed by Terraform.
prometheus:
  serviceAccount:
    name: prometheus
    create: false
  prometheusSpec:
    retention: ${retention_days}
    retentionSize: 2GB
    serviceMonitorSelectorNilUsesHelmValues: false
    podMonitorSelectorNilUsesHelmValues: false
    externalUrl: https://prometheus.finguard.local
    enableRemoteWriteReceiver: false
    resources:
      requests:
        cpu: ${prometheus_requests_cpu}
        memory: ${prometheus_requests_memory}
      limits:
        cpu: ${prometheus_limits_cpu}
        memory: ${prometheus_limits_memory}
    ${is_dev ? "storageSpec:\n      emptyDir: {}" : "storageSpec:\n      volumeClaimTemplate:\n        spec:\n          resources:\n            requests:\n              storage: ${storage_size}\n          storageClassName: ${storage_class_name}"}

# Disable control-plane components
kubeApiServer:
  enabled: false
kubeControllerManager:
  enabled: false
kubeScheduler:
  enabled: false
kubelet:
  enabled: true
kubeProxy:
  enabled: false
kubeEtcd:
  enabled: false
coreDns:
  enabled: false

grafana:
  grafana.ini:
    server:
      root_url: https://grafana.finguard.local
  enabled: true
  admin:
    existingSecret: ${jsonencode(grafana_admin_secret)}
    userKey: admin-user
    passwordKey: admin-password
  sidecar:
    dashboards:
      enabled: true
    datasources:
      enabled: true
  resources:
    requests:
      cpu: ${grafana_requests_cpu}
      memory: ${grafana_requests_memory}
    limits:
      cpu: ${grafana_limits_cpu}
      memory: ${grafana_limits_memory}
  persistence:
    enabled: ${is_dev ? "false" : "true"}
    size: ${is_dev ? "" : "5Gi"}
    storageClassName: ${is_dev ? "" : storage_class_name}
  serviceAccount:
    name: grafana
    create: false

prometheusOperator:
  admissionWebhooks:
    enabled: true
    patch:
      enabled: true
  kubeletEndpointsEnabled: true

alertmanager:
  enabled: false

nodeExporter:
  enabled: true

prometheus-node-exporter:
  resources:
    requests:
      cpu: ${nodeexporter_requests_cpu}
      memory: ${nodeexporter_requests_mem}
    limits:
      cpu: ${nodeexporter_limits_cpu}
      memory: ${nodeexporter_limits_mem}
  tolerations:
    - key: node-role.kubernetes.io/control-plane
      operator: Exists
      effect: NoSchedule
  serviceAccount:
    name: node-exporter
    create: false

kubeStateMetrics:
  enabled: true

kube-state-metrics:
  resources:
    requests:
      cpu: ${ksmetrics_requests_cpu}
      memory: ${ksmetrics_requests_mem}
    limits:
      cpu: ${ksmetrics_limits_cpu}
      memory: ${ksmetrics_limits_mem}
  serviceAccount:
    name: kube-state-metrics
    create: false

prometheusAdapter:
  enabled: false