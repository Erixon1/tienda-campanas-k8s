#!/usr/bin/env bash
# Despliegue completo del prototipo en un cluster kind local.
# Requisitos: docker, kind, kubectl y helm instalados.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== 1/6 Cluster kind =="
kind get clusters | grep -qx tienda || kind create cluster --config kind/cluster.yaml

echo "== 2/6 Imagenes =="
for servicio in pedidos-api catalogo-api worker; do
  docker build -t "tienda/$servicio:1.0" "services/$servicio"
  kind load docker-image "tienda/$servicio:1.0" --name tienda
done

echo "== 3/6 metrics-server (necesario para el HPA) =="
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
# kind usa certificados autofirmados en el kubelet.
kubectl -n kube-system patch deployment metrics-server --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' || true

echo "== 4/6 Monitoreo (Prometheus + Grafana) =="
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
helm repo update >/dev/null
helm upgrade --install monitoreo prometheus-community/kube-prometheus-stack \
  --namespace monitoring --create-namespace \
  -f monitoring/values-kube-prometheus-stack.yaml --wait --timeout 10m

echo "== 5/6 Aplicacion =="
kubectl apply -f k8s/
kubectl apply -f monitoring/servicemonitor.yaml -f monitoring/alertas.yaml -f monitoring/dashboard-configmap.yaml

echo "== 6/6 Esperando a que todo este listo =="
kubectl -n tienda rollout status statefulset/postgres --timeout=180s
for d in redis pedidos-api catalogo-api worker gateway simulador-compras; do
  kubectl -n tienda rollout status "deployment/$d" --timeout=180s
done

echo
echo "Aplicacion : http://localhost:8080"
echo "Grafana    : http://localhost:3000  (admin / tienda-demo)  panel: Tienda en campaña - prototipo"
echo "Prometheus : http://localhost:9090/alerts"
