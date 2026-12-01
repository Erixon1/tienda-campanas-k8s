# Aplica en un cluster ya desplegado los cambios del catalogo y de la pagina web.
# Recrea la base de datos de PostgreSQL (se pierden los pedidos de prueba anteriores).
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

Write-Host "== 1/4 Imagenes =="
foreach ($servicio in "catalogo-api", "pedidos-api") {
    docker build -t "tienda/${servicio}:1.0" "services/$servicio"
    kind load docker-image "tienda/${servicio}:1.0" --name tienda
}

Write-Host "== 2/4 Base de datos con el nuevo catalogo =="
kubectl -n tienda delete statefulset postgres --ignore-not-found
kubectl -n tienda delete pvc datos-postgres-0 --ignore-not-found
kubectl apply -f k8s/
kubectl -n tienda rollout status statefulset/postgres --timeout=180s

Write-Host "== 3/4 Cache y servicios =="
kubectl -n tienda exec deploy/redis -- redis-cli FLUSHALL
foreach ($d in "catalogo-api", "pedidos-api", "worker", "simulador-compras", "gateway") {
    kubectl -n tienda rollout restart "deployment/$d"
}
foreach ($d in "catalogo-api", "pedidos-api", "worker", "simulador-compras", "gateway") {
    kubectl -n tienda rollout status "deployment/$d" --timeout=180s
}

Write-Host "== 4/4 Listo =="
Write-Host "Tienda: http://localhost:8080  (si no ves cambios, recarga con Ctrl+F5)"
