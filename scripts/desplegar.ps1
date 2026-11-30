# Despliegue completo del prototipo en un cluster kind local (Windows PowerShell).
# Requisitos: Docker Desktop en ejecucion, kind, kubectl y helm instalados.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

Write-Host "== 1/6 Cluster kind =="
if (-not ((kind get clusters) -contains "tienda")) {
    kind create cluster --config kind/cluster.yaml
}

Write-Host "== 2/6 Imagenes =="
foreach ($servicio in "pedidos-api", "catalogo-api", "worker") {
    docker build -t "tienda/${servicio}:1.0" "services/$servicio"
    kind load docker-image "tienda/${servicio}:1.0" --name tienda
}

Write-Host "== 3/6 metrics-server (necesario para el HPA) =="
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
# kind usa certificados autofirmados en el kubelet.
'[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' |
    Set-Content -Encoding ascii "$env:TEMP\parche-metrics.json"
kubectl -n kube-system patch deployment metrics-server --type=json --patch-file "$env:TEMP\parche-metrics.json"

Write-Host "== 4/6 Monitoreo (Prometheus + Grafana) =="
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install monitoreo prometheus-community/kube-prometheus-stack `
    --namespace monitoring --create-namespace `
    -f monitoring/values-kube-prometheus-stack.yaml --wait --timeout 10m

Write-Host "== 5/6 Aplicacion =="
kubectl apply -f k8s/
kubectl apply -f monitoring/servicemonitor.yaml -f monitoring/alertas.yaml -f monitoring/dashboard-configmap.yaml

Write-Host "== 6/6 Esperando a que todo este listo =="
kubectl -n tienda rollout status statefulset/postgres --timeout=180s
foreach ($d in "redis", "pedidos-api", "catalogo-api", "worker", "gateway", "simulador-compras") {
    kubectl -n tienda rollout status "deployment/$d" --timeout=180s
}

Write-Host ""
Write-Host "Aplicacion : http://localhost:8080"
Write-Host "Grafana    : http://localhost:3000  (admin / tienda-demo)  panel: Tienda en campaña - prototipo"
Write-Host "Prometheus : http://localhost:9090/alerts"
