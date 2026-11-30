# Evidencias de las pruebas

Guardar aquí las capturas y registros obtenidos al ejecutar el prototipo. La rúbrica pide
evidenciar el escalado y la recuperación; con esta lista queda cubierto.

| # | Archivo sugerido | Qué debe mostrar | Comando o pantalla |
|---|---|---|---|
| 1 | `01-pods-servicios.png` | Todos los Pods en Running, Services y HPA | `kubectl -n tienda get pods,svc,hpa -o wide` |
| 2 | `02-tienda.png` | Página de la tienda con un pedido CONFIRMADO | http://localhost:8080 |
| 3 | `03-hpa-antes.png` | HPA con 2 réplicas antes de la carga | `kubectl -n tienda get hpa` |
| 4 | `04-hpa-escalando.png` | HPA con más réplicas durante la carga | `kubectl -n tienda get hpa -w` |
| 5 | `05-k6-resumen.txt` | Resumen de k6 (peticiones, p95, errores) | `kubectl -n tienda logs job/carga-k6 > evidencias/05-k6-resumen.txt` |
| 6 | `06-grafana-carga.png` | Panel con réplicas, peticiones/s, latencia y CPU durante la carga | Grafana |
| 7 | `07-hpa-despues.png` | HPA de vuelta en 2 réplicas | `kubectl -n tienda get hpa` |
| 8 | `08-falla-pod.txt` | Salida de la prueba de falla de Pod | `./pruebas/falla-pod.sh \| tee evidencias/08-falla-pod.txt` |
| 9 | `09-falla-nodo.txt` | Salida de la prueba de falla de nodo | `./pruebas/falla-nodo.sh \| tee evidencias/09-falla-nodo.txt` |
| 10 | `10-grafana-falla.png` | Caída y recuperación de réplicas en el panel | Grafana |
| 11 | `11-alertas.png` | Alertas en estado Firing durante la falla | http://localhost:9090/alerts |
| 12 | `12-cola.png` | Cola creciendo con los workers en 0 y vaciándose al volver | Grafana |
| 13 | `13-oferta-relampago.txt` | 50 confirmados, 150 rechazados y stock final 0 | `./pruebas/oferta-relampago.sh \| tee evidencias/13-oferta-relampago.txt` |

Anotar además los tiempos medidos (segundos hasta recuperar las réplicas) para citarlos en
la sustentación.
