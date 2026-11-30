#!/usr/bin/env bash
# Prueba de consistencia: 200 compradores intentan llevarse a la vez un producto
# con solo 50 unidades. Resultado esperado: exactamente 50 pedidos CONFIRMADO,
# 150 RECHAZADO_SIN_STOCK y stock final 0 (nunca negativo).
# Antes de ejecutarla, conviene detener el simulador para que no compre el mismo producto:
#   kubectl -n tienda scale deployment simulador-compras --replicas=0
set -euo pipefail
NS=tienda
URL=${URL:-http://localhost:8080}
PRODUCTO=${PRODUCTO:-3}

sql() { kubectl -n "$NS" exec postgres-0 -- psql -U tienda -d tienda -Atc "$1"; }

echo "Stock inicial del producto $PRODUCTO: $(sql "SELECT stock FROM productos WHERE id = $PRODUCTO")"
seq 200 | xargs -P 40 -I{} curl -s -o /dev/null -X POST "$URL/api/pedidos" \
  -H 'Content-Type: application/json' \
  -d "{\"cliente\":\"relampago-{}\",\"producto_id\":$PRODUCTO,\"cantidad\":1}"
echo "200 pedidos enviados; esperando a que la cola se vacie..."
sleep 10
sql "SELECT estado, count(*) FROM pedidos WHERE producto_id = $PRODUCTO AND cliente LIKE 'relampago-%' GROUP BY estado"
echo "Stock final: $(sql "SELECT stock FROM productos WHERE id = $PRODUCTO")"
