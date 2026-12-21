#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

cluster="${1:-finguard}"
[[ "$cluster" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "Use a lowercase kind cluster name." >&2; exit 2; }
workspace=".finguard/kind/$cluster"
mkdir -p "$workspace"
root="$PWD"
if [[ "${OSTYPE:-}" == msys* ]]; then
  root=$(pwd -W)
fi
export KUBECONFIG="$root/$workspace/kubeconfig"
export HELM_REPOSITORY_CONFIG="$root/$workspace/helm-repositories.yaml"
export HELM_REPOSITORY_CACHE="$root/$workspace/helm-cache"
export KIND_EXPERIMENTAL_PROVIDER=docker
context="kind-$cluster"

python scripts/test-kind.py --verify-docker
clusters=$(kind get clusters)
if grep -Fxq "$cluster" <<< "$clusters"; then
  kind export kubeconfig --name "$cluster" --kubeconfig "$KUBECONFIG"
else
  kind create cluster --name "$cluster" --kubeconfig "$KUBECONFIG" --wait 4m \
    --image kindest/node:v1.36.4@sha256:099e049362a1526b2db71494e1947aae99bd16290d7c895f2b7ea312e3cbfaed
fi

python scripts/test-kind.py --cluster "$cluster" --kubeconfig "$KUBECONFIG" --verify-only
kube=(kubectl --context "$context")
install=(helm upgrade --install --kube-context "$context" --wait --timeout 5m --create-namespace)

docker build --tag finguard:kind app
image_id=$(docker image inspect finguard:kind --format '{{.Id}}')
image_tag="kind-${image_id#sha256:}"
docker tag finguard:kind "finguard:$image_tag"
kind load docker-image "finguard:$image_tag" --name "$cluster"
"${install[@]}" envoy-gateway oci://docker.io/envoyproxy/gateway-helm \
  --version v1.10.1 -n envoy-gateway-system
"${install[@]}" cert-manager \
  https://charts.jetstack.io/charts/cert-manager-v1.22.0.tgz \
  -n cert-manager --set crds.enabled=true
"${kube[@]}" apply -f k8s/kind/issuers.yaml
"${kube[@]}" wait --for=condition=Ready clusterissuer/ca-issuer --timeout=120s

"${install[@]}" argocd argo-cd --repo https://argoproj.github.io/argo-helm \
  --version 10.20.12 -n argocd -f infra/modules/argocd/values/argocd.yaml.tpl

"${kube[@]}" create namespace monitoring --dry-run=client -o yaml | "${kube[@]}" apply -f -
if [[ -z $("${kube[@]}" -n monitoring get secret finguard-grafana-admin --ignore-not-found -o name) ]]; then
  python -c 'import secrets, json; print(json.dumps({"apiVersion":"v1","kind":"Secret","metadata":{"name":"finguard-grafana-admin"},"stringData":{"admin-user":"admin","admin-password":secrets.token_urlsafe(32)}}))' \
    | "${kube[@]}" -n monitoring create -f -
fi
"${install[@]}" kube-prometheus-stack kube-prometheus-stack \
  --repo https://prometheus-community.github.io/helm-charts --version 96.8.2 \
  -n monitoring -f k8s/kind/values-monitoring.yaml

"${install[@]}" finguard-gateway deploy/helm/platform-gateway \
  -n envoy-gateway-system -f k8s/kind/values-gateway.yaml
"${install[@]}" finguard deploy/helm/finguard -n finguard \
  -f k8s/kind/values-finguard.yaml --set-string "image.tag=$image_tag"

python scripts/test-kind.py --cluster "$cluster" --kubeconfig "$KUBECONFIG"
