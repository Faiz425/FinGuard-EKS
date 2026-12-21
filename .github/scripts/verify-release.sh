#!/usr/bin/env bash
set -euo pipefail

config_dir=$(mktemp -d)
trap 'rm -f "$config_dir/kubeconfig"; rmdir "$config_dir"' EXIT
export KUBECONFIG="$config_dir/kubeconfig"
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION" \
  --kubeconfig "$KUBECONFIG" --alias "$CLUSTER_NAME" >/dev/null
kube=(kubectl --kubeconfig "$KUBECONFIG" --context "$CLUSTER_NAME")

for ((attempt = 1; attempt <= 36; attempt++)); do
  app=$("${kube[@]}" get application finguard -n argocd -o json --request-timeout=10s || printf '{}')
  deploy=$("${kube[@]}" get deployment finguard -n finguard -o json --request-timeout=10s || printf '{}')
  route=$("${kube[@]}" get httproute finguard -n finguard -o json --request-timeout=10s || printf '{}')
  gateway=$("${kube[@]}" get gateway finguard -n envoy-gateway-system -o json --request-timeout=10s || printf '{}')
  if jq -e --arg revision "$EXPECTED_REVISION" '
      .status.health.status == "Healthy" and
      .status.operationState.phase == "Succeeded" and
      .status.operationState.syncResult.revision == $revision and
      (.status.operationState.operation.initiatedBy.automated // false) == false
    ' <<< "$app" >/dev/null &&
    jq -e --arg image "$EXPECTED_IMAGE" '
      .status.observedGeneration == .metadata.generation and
      .status.updatedReplicas == 1 and .status.availableReplicas == 1 and
      any(.spec.template.spec.containers[]?; .name == "finguard" and .image == $image)
    ' <<< "$deploy" >/dev/null &&
    jq -e '
      .metadata.generation as $generation |
      any(.status.conditions[]?; .type == "Programmed" and .status == "True" and .observedGeneration == $generation)
    ' <<< "$gateway" >/dev/null &&
    jq -e '
      .metadata.generation as $generation |
      any(.status.parents[]?;
        .controllerName == "gateway.envoyproxy.io/gatewayclass-controller" and
        .parentRef.name == "finguard" and .parentRef.namespace == "envoy-gateway-system" and
        .parentRef.sectionName == "https-finguard" and
        ([.conditions[] | select(.status == "True" and .observedGeneration == $generation) | .type] |
          index("Accepted") != null and index("ResolvedRefs") != null))
    ' <<< "$route" >/dev/null; then
    printf 'Argo CD synced %s at %s. The deployment is available and the route is accepted.\n' "$EXPECTED_IMAGE" "$EXPECTED_REVISION"
    exit 0
  fi
  jq -r '"Argo CD \(.status.sync.status // "Pending") / \(.status.health.status // "Pending")"' <<< "$app"
  sleep 10
done

echo 'Timed out waiting for the expected Git revision, deployment, Gateway and HTTPRoute.' >&2
exit 1
