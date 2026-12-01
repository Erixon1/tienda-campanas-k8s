#!/usr/bin/env bash
# Aplica en un cluster ya desplegado los cambios del catalogo y de la pagina web.
# Recrea la base de datos de PostgreSQL (se pierden los pedidos de prueba anteriores).
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== 1/4 Imagenes =="
for servicio in catalogo-api pedidos-api; do
  docker build -t "tienda/$servicio:1.0" "services/$servicio"
  kind load docker-image "tienda/$servicio:1.0" --name tienda
done

echo "== 2/4 Base de datos con el nuevo catalogo =="
kubectl -n tienda delete statefulset postgres --ignore-not-found
kubectl -n tienda delete pvc datos-postgres-0 --ignore-not-found
kubectl apply -f k8s/
kubectl -n tienda rollout status statefulset/postgres --timeout=180s

echo "== 3/4 Cache y servicios =="
kubectl -n tienda exec deploy/redis -- redis-cli FLUSHALL
for d in catalogo-api pedidos-api worker simulador-compras gateway; do
  kubectl -n tienda rollout restart "deployment/$d"
done
for d in catalogo-api pedidos-api worker simulador-compras gateway; do
  kubectl -n tienda rollout status "deployment/$d" --timeout=180s
done

echo "== 4/4 Listo =="
echo "Tienda: http://localhost:8080  (si no ves cambios, recarga con Ctrl+F5)"
