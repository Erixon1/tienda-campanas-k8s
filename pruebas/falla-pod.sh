#!/usr/bin/env bash
# Prueba de falla 1: eliminar un Pod del catalogo-api y medir cuanto tarda
# el Deployment en volver a tener todas sus replicas disponibles.
# Mientras corre, se consulta el servicio cada 0,5 s para evidenciar que no se interrumpe.
set -euo pipefail
NS=tienda
URL=${URL:-http://localhost:8080/api/productos/7}

victima=$(kubectl -n "$NS" get pod -l app=catalogo-api -o jsonpath='{.items[0].metadata.name}')
deseadas=$(kubectl -n "$NS" get deploy catalogo-api -o jsonpath='{.spec.replicas}')
echo "Replicas deseadas: $deseadas. Pod a eliminar: $victima"
kubectl -n "$NS" get pod -l app=catalogo-api -o wide

inicio=$(date +%s)
kubectl -n "$NS" delete pod "$victima" --wait=false

ok=0; fallos=0
while true; do
  codigo=$(curl -s -o /dev/null -m 2 -w '%{http_code}' "$URL" || echo 000)
  if [ "$codigo" = "200" ]; then ok=$((ok+1)); else fallos=$((fallos+1)); fi
  disponibles=$(kubectl -n "$NS" get deploy catalogo-api -o jsonpath='{.status.availableReplicas}')
  nuevos=$(kubectl -n "$NS" get pod -l app=catalogo-api --no-headers | grep -vc "$victima" || true)
  printf '%3ss  HTTP %s  disponibles=%s/%s\n' "$(( $(date +%s) - inicio ))" "$codigo" "${disponibles:-0}" "$deseadas"
  if [ "${disponibles:-0}" -ge "$deseadas" ] && [ "$nuevos" -ge "$deseadas" ]; then break; fi
  sleep 0.5
done

echo
echo "Recuperacion completa en $(( $(date +%s) - inicio )) s. Consultas correctas: $ok, fallidas: $fallos"
kubectl -n "$NS" get pod -l app=catalogo-api -o wide
