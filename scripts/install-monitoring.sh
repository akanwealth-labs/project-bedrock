#!/usr/bin/env bash
# Installs kube-prometheus-stack as release "kps" in namespace "monitoring".
set -euo pipefail
cd "$(dirname "$0")/.."
helm upgrade --install kps oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack --version 96.2.2 \
  -n monitoring --create-namespace \
  -f monitoring/kps-values.yaml \
  --wait --timeout 10m
kubectl get pods -n monitoring
echo "Grafana: kubectl port-forward -n monitoring svc/kps-grafana 3000:80"
echo "Login:   admin / \$(kubectl get secret -n monitoring kps-grafana -o jsonpath='{.data.admin-password}' | base64 -d)"
