#!/usr/bin/env python3
"""Smoke-test the FinGuard Gateway and SQLite persistence in a named kind cluster."""

import argparse
import base64
import contextlib
import http.client
import json
import os
from pathlib import Path
import re
import secrets
import socket
import ssl
import subprocess
import tempfile
import time
from urllib.parse import urlencode


def output(*command):
    return subprocess.check_output(command, text=True, timeout=125).strip()


def verify_docker():
    context = output("docker", "context", "show")
    host = os.environ.get("DOCKER_HOST")
    if os.environ.get("DOCKER_CONTEXT") or not host:
        host = output("docker", "context", "inspect", context, "--format", "{{.Endpoints.docker.Host}}")
    if not host.startswith(("unix:///", "npipe:////./pipe/")):
        raise RuntimeError("Use a local Docker socket or Windows named pipe.")
    if output("docker", "info", "--format", "{{.OSType}}") != "linux":
        raise RuntimeError("kind requires the local Docker Linux engine.")


def verify_context(kube, cluster, context):
    config = json.loads(kube("config", "view", "--minify", "-o", "json"))
    endpoint = config["clusters"][0]["cluster"]
    auth = config["users"][0]["user"]
    match = re.fullmatch(r"https://127\.0\.0\.1:(\d+)", endpoint["server"])
    if (config["current-context"] != context or not match
            or any(key in endpoint for key in ("proxy-url", "tls-server-name", "insecure-skip-tls-verify"))
            or set(auth) != {"client-certificate-data", "client-key-data"}):
        raise RuntimeError("Use the dedicated kubeconfig exported by kind for a loopback API server.")
    verify_docker()
    nodes = output("docker", "ps", "--filter", f"label=io.x-k8s.kind.cluster={cluster}", "-q").splitlines()
    for node in nodes:
        ports = json.loads(output("docker", "inspect", "--format", "{{json .NetworkSettings.Ports}}", node))
        if any(binding == {"HostIp": "127.0.0.1", "HostPort": match[1]}
               for binding in ports.get("6443/tcp") or []):
            return
    raise RuntimeError("The Kubernetes API port is not published by the named local kind cluster.")


def eventually(check, timeout=120):
    deadline = time.monotonic() + timeout
    while True:
        result = check()
        if result:
            return result
        if time.monotonic() >= deadline:
            raise RuntimeError(f"Timed out after {timeout}s waiting for {check.__name__}")
        time.sleep(2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--kubeconfig", type=Path)
    parser.add_argument("--cluster", default="finguard")
    parser.add_argument("--verify-docker", action="store_true")
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args()
    if args.verify_docker:
        verify_docker()
        return
    if args.kubeconfig is None:
        parser.error("--kubeconfig is required")
    context = f"kind-{args.cluster}"
    kubectl = ["kubectl", "--kubeconfig", str(args.kubeconfig), "--context", context]

    def kube(*options):
        return output(*kubectl, *options)

    verify_context(kube, args.cluster, context)
    if args.verify_only:
        print(f"Verified {context} against the named local Docker kind cluster.")
        return

    namespaces = {
        "finguard.local": "finguard",
        "argocd.finguard.local": "argocd",
        "prometheus.finguard.local": "monitoring",
        "grafana.finguard.local": "monitoring",
    }
    gateway_ns = "envoy-gateway-system"
    kube("wait", "gatewayclass/finguard-envoy", "--for=condition=Accepted", "--timeout=90s")
    kube("wait", "-n", gateway_ns, "gateway/finguard", "--for=condition=Programmed", "--timeout=90s")
    kube("wait", "-n", gateway_ns, "certificate", "--all", "--for=condition=Ready", "--timeout=90s")
    kube("rollout", "status", "-n", "finguard", "deployment/finguard", "--timeout=90s")

    def routes_ready():
        routes = [(host.split(".")[0], namespace, f"https-{host.split('.')[0]}")
                  for host, namespace in namespaces.items()]
        for name, namespace, listener in [*routes, ("finguard-redirect", gateway_ns, "http")]:
            route = json.loads(kube("get", "httproute", name, "-n", namespace, "-o", "json"))
            parents = route.get("status", {}).get("parents", [])
            expected_ref = ("finguard", gateway_ns, listener)
            if not any(
                parent.get("controllerName") == "gateway.envoyproxy.io/gatewayclass-controller"
                and (ref.get("name"), ref.get("namespace", namespace), ref.get("sectionName")) == expected_ref
                and {"Accepted", "ResolvedRefs"} <= {
                    condition["type"] for condition in parent.get("conditions", [])
                    if condition.get("status") == "True"
                    and condition.get("observedGeneration") == route["metadata"]["generation"]
                }
                for parent in parents if (ref := parent.get("parentRef"))
            ):
                return False
        return True

    eventually(routes_ready)
    print("GatewayClass Accepted, Gateway Programmed, five routes Accepted/ResolvedRefs and four Certificates Ready.")
    verifier = (*kubectl, "--as=finguard-kind-verifier", "--as-group=finguard:release-verifiers", "auth", "can-i")
    for namespace, resource in [("finguard", "deployment/finguard"), ("finguard", "httproute/finguard"),
                                (gateway_ns, "gateway/finguard"), ("argocd", "application.argoproj.io/finguard")]:
        assert output(*verifier, "get", resource, "-n", namespace) == "yes", resource
    for verb, resource in [("list", "secrets"), ("patch", "deployment/finguard")]:
        check = subprocess.run([*verifier, verb, resource, "-n", "finguard"],
                               capture_output=True, text=True, timeout=15)
        assert check.returncode == 1 and check.stdout.strip() == "no", (verb, resource)
    print("Release verifier can read the four named resources and is denied Secret listing and deployment writes.")
    label = "gateway.envoyproxy.io/owning-gateway-name=finguard"
    service = kube("get", "service", "-n", gateway_ns, "-l", label, "-o", "jsonpath={.items[0].metadata.name}")
    encoded_ca = kube(
        "get", "secret", "finguard-root-ca", "-n", "cert-manager",
        "-o", r"jsonpath={.data.tls\.crt}",
    )
    trust = ssl.create_default_context(cadata=base64.b64decode(encoded_ca).decode("ascii"))

    with tempfile.TemporaryFile(mode="w+t") as log, subprocess.Popen(
        [*kubectl, "-n", gateway_ns, "port-forward", "--address", "127.0.0.1", f"svc/{service}", ":80", ":443"],
        stdout=log, stderr=subprocess.STDOUT, text=True,
    ) as forward:
        try:
            def ports_ready():
                log.seek(0)
                ports = re.findall(r"Forwarding from 127\.0\.0\.1:(\d+) ->", log.read())
                if forward.poll() is not None:
                    raise RuntimeError("Local Gateway port-forward exited.")
                return tuple(map(int, ports)) if len(ports) == 2 else None

            http_port, tls_port = eventually(ports_ready, 15)

            def request(host, path, method="GET", data=None, headers=None, use_tls=True):
                request_headers = {"Host": host, **(headers or {})}
                connection = http.client.HTTPConnection("127.0.0.1", http_port, timeout=10)
                if use_tls:
                    raw = socket.create_connection(("127.0.0.1", tls_port), timeout=10)
                    try:
                        connection.sock = trust.wrap_socket(raw, server_hostname=host)
                    except BaseException:
                        raw.close()
                        raise
                with contextlib.closing(connection):
                    connection.request(method, path, data, request_headers)
                    response = connection.getresponse()
                    return response.status, dict(response.getheaders()), response.read()

            for host, path in {
                "finguard.local": "/ready",
                "argocd.finguard.local": "/healthz",
                "prometheus.finguard.local": "/-/ready",
                "grafana.finguard.local": "/api/health",
            }.items():
                status, headers, _ = request(host, path, use_tls=False)
                assert status == 308 and {key.lower(): value for key, value in headers.items()}["location"] == f"https://{host}{path}", host
                eventually(lambda: request(host, path)[0] == 200)
                print(f"{host}{path}  HTTP 308, CA-verified HTTPS 200")

            app_host = "finguard.local"
            for path, state in (("/health", "healthy"), ("/ready", "ready")):
                code, _, body = request(app_host, path)
                assert code == 200 and json.loads(body)["status"] == state, path
            code, _, balance = request(app_host, "/api/balance")
            assert code == 200 and json.loads(balance) == {"balance": 2669.5}
            code, _, transactions = request(app_host, "/api/transactions")
            assert code == 200 and len(json.loads(transactions)) == 5
            assert request(app_host, "/metrics")[0] == 200

            username = f"demo-{secrets.token_hex(5)}"
            headers = {"Content-Type": "application/json", "Origin": f"https://{app_host}", "X-FinGuard-Request": "1"}
            code, response_headers, account = request(
                app_host, "/api/workspace/register", "POST",
                json.dumps({"username": username, "password": secrets.token_urlsafe(20)}), headers,
            )
            assert code == 200
            cookie = {key.lower(): value for key, value in response_headers.items()}["set-cookie"]
            assert all(flag in cookie for flag in ("Secure", "HttpOnly", "SameSite=Strict"))
            headers["Cookie"] = cookie.split(";", 1)[0]
            headers["X-FinGuard-CSRF"] = json.loads(account)["csrf"]
            code, _, payload = request(
                app_host, "/api/workspace/simulations", "POST",
                json.dumps({"scenario": "account-takeover"}), headers,
            )
            assert code == 200
            run = json.loads(payload)["run"]
            kube("rollout", "restart", "-n", "finguard", "deployment/finguard")
            kube("rollout", "status", "-n", "finguard", "deployment/finguard", "--timeout=90s")
            eventually(lambda: request(app_host, "/ready")[0] == 200)
            code, _, workspace = request(app_host, "/api/workspace", headers=headers)
            assert code == 200 and run in json.loads(workspace)["data"]["runs"]
            print("FinGuard health, readiness, fixture APIs, Secure session and SQLite-backed simulation survived a pod restart.")

            def targets_healthy():
                code, _, payload = request("prometheus.finguard.local", "/api/v1/targets?state=active")
                if code != 200:
                    return False
                targets = json.loads(payload)["data"]["activeTargets"]
                expected = {"finguard-envoy-proxy", "finguard-envoy-controller", "finguard"}
                healthy = {
                    name for name in expected for target in targets
                    if f"/{name}/" in target["scrapePool"] and target["health"] == "up"
                }
                return expected <= healthy

            eventually(targets_healthy)
            print("Prometheus reports healthy Envoy controller, Envoy proxy and FinGuard scrape targets.")

            for series in ("envoy_http_downstream_rq_total", "envoy_http_downstream_rq_time_bucket"):
                query = "/api/v1/query?" + urlencode({"query": series})
                code, _, payload = request("prometheus.finguard.local", query)
                assert code == 200 and json.loads(payload)["data"]["result"], series
            print("Prometheus queried both the Envoy request counter and latency histogram.")
        finally:
            forward.terminate()


if __name__ == "__main__":
    main()
