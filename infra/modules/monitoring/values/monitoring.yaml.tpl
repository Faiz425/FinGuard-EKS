# Disable global registry prefix to avoid double-prefixing image URLs
global:
  registry: ""

# ServiceAccount configuration - use pre-created IRSA accounts
prometheus:
  serviceAccount:
    name: prometheus
    create: false
  prometheusSpec:
    retention: ${retention_days}
    serviceMonitorSelectorNilUsesHelmValues: false
    podMonitorSelectorNilUsesHelmValues: false
    enableRemoteWriteReceiver: false
    resources:
      requests:
        cpu: ${prometheus_requests_cpu}
        memory: ${prometheus_requests_memory}
      limits:
        cpu: ${prometheus_limits_cpu}
        memory: ${prometheus_limits_memory}
    image:
      repository: prometheus/prometheus
      tag: v2.53.2
      pullPolicy: IfNotPresent
  # Storage configuration
  ${is_dev ? "prometheusSpec:\n    storageSpec:\n      emptyDir: {}" : "prometheusSpec:\n    storageSpec:\n      volumeClaimTemplate:\n        spec:\n          resources:\n            requests:\n              storage: ${storage_size}\n          storageClassName: ${storage_class_name}"}

# Disable control-plane components
kubeApiServer:
  enabled: false
kubeControllerManager:
  enabled: false
kubeScheduler:
  enabled: false
kubelet:
  enabled: false
kubeProxy:
  enabled: false
kubeEtcd:
  enabled: false
coreDns:
  enabled: false

grafana:
  enabled: true
  adminPassword: ${grafana_admin_password}
  image:
    repository: grafana/grafana
    tag: 10.4.1
    pullPolicy: IfNotPresent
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
    enabled: false
    patch:
      enabled: false
  image:
    registry: ""
    repository: prometheus-operator/prometheus-operator
    tag: v0.74.0
    pullPolicy: IfNotPresent

alertmanager:
  enabled: false

nodeExporter:
  enabled: true
  image:
    registry: ""
    repository: prometheus/node-exporter
    tag: v1.8.1
    pullPolicy: IfNotPresent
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
  image:
    registry: ""
    repository: kube-state-metrics/kube-state-metrics
    tag: v2.10.1
    pullPolicy: IfNotPresent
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