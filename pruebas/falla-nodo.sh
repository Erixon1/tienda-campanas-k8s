#!/usr/bin/env bash
# Prueba de falla 2: apagar un nodo worker del cluster kind.
# Se elige el worker que NO aloja PostgreSQL ni Redis, porque en el prototipo
# esas dos piezas tienen una sola instancia (en la nube son servicios Multi-AZ).
# Resultado esperado: el nodo pasa a NotReady (~40 s) y, 30 s despues, sus Pods
# se recrean en el otro nodo. El servicio sigue respondiendo con las replicas restantes.
set -euo pipefail
NS=tienda
URL=${URL:-http://localhost:8080/api/productos/7}

nodos_datos=$(kubectl -n "$NS" get pod -l 'app in (postgres,redis)' -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | sort -u)
nodo=$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o name | sed 's|node/||' | grep -vxF "$nodos_datos" | head -n 1 || true)
if [ -z "$nodo" ]; then
  echo "PostgreSQL y Redis estan en workers distintos; no hay un worker libre para apagar."
  echo "Mueve Redis al nodo de PostgreSQL con: kubectl -n $NS delete pod -l app=redis   (y vuelve a intentar)"
  exit 1
fi

echo "Nodo a apagar: $nodo"
kubectl -n "$NS" get pod -o wide
inicio=$(date +%s)
docker stop "$nodo" >/dev/null

ok=0; fallos=0
while [ $(( $(date +%s) - inicio )) -lt 150 ]; do
  codigo=$(curl -s -o /dev/null -m 2 -w '%{http_code}' "$URL" || echo 000)
  if [ "$codigo" = "200" ]; then ok=$((ok+1)); else fallos=$((fallos+1)); fi
  estado=$(kubectl get node "$nodo" --no-headers | awk '{print $2}')
  listos=$(kubectl -n "$NS" get deploy catalogo-api -o jsonpath='{.status.availableReplicas}')
  printf '%3ss  HTTP %s  nodo=%s  catalogo-api disponibles=%s\n' "$(( $(date +%s) - inicio ))" "$codigo" "$estado" "${listos:-0}"
  sleep 2
done

echo
echo "Consultas correctas: $ok, fallidas: $fallos"
kubectl get nodes
kubectl -n "$NS" get pod -o wide
echo
echo "Para restaurar el nodo: docker start $nodo"
