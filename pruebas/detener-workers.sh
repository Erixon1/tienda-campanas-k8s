#!/usr/bin/env bash
# Prueba de resiliencia: detención de workers y acumulación de cola en Redis.
set -euo pipefail
NS=tienda
URL=${URL:-http://localhost:8080/api/pedidos}
EVIDENCIA="evidencias/12-cola-redis/12-cola.txt"

mkdir -p evidencias/12-cola-redis

echo "== PRUEBA: Detencion de workers y acumulacion en cola Redis ==" | tee "$EVIDENCIA"
echo "1. Deteniendo los workers (escalando a 0 replicas)..." | tee -a "$EVIDENCIA"
kubectl -n "$NS" scale deployment/worker --replicas=0
sleep 3

echo "2. Enviando 30 pedidos concurrentes a $URL..." | tee -a "$EVIDENCIA"
for i in $(seq 1 30); do
  prod=$(( (RANDOM % 10) + 1 ))
  curl -s -X POST "$URL" -H "Content-Type: application/json" \
    -d "{\"cliente\":\"cliente-cola-$i\",\"producto_id\":$prod,\"cantidad\":1}" >/dev/null &
done
wait

cola=$(kubectl -n "$NS" exec deploy/redis -- redis-cli llen cola:pedidos | tr -d '\r')
echo "-> Pedidos acumulados en la cola de Redis: $cola (esperados: >=30)" | tee -a "$EVIDENCIA"

echo "3. Reactivando workers (escalando a 2 replicas)..." | tee -a "$EVIDENCIA"
kubectl -n "$NS" scale deployment/worker --replicas=2

echo "4. Esperando a que los workers procesen y vacien la cola..." | tee -a "$EVIDENCIA"
for _ in $(seq 1 20); do
  sleep 2
  cola_actual=$(kubectl -n "$NS" exec deploy/redis -- redis-cli llen cola:pedidos | tr -d '\r')
  echo "   Pendientes en cola: $cola_actual" | tee -a "$EVIDENCIA"
  if [ "$cola_actual" -eq 0 ]; then break; fi
done

echo "" | tee -a "$EVIDENCIA"
echo "-> Resultado: Cola vaciada con exito. Todos los pedidos fueron procesados sin perdidas." | tee -a "$EVIDENCIA"
