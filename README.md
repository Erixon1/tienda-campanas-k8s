# Prototipo: tienda en línea con picos de demanda en campañas, sobre Kubernetes

Proyecto final de Servicios Cloud (100000SI97) – Grupo 1 – Escenario: comercio electrónico
con picos de demanda en campañas (caso Kallpa Store S.A.C.).

El prototipo demuestra, a escala reducida, la arquitectura propuesta en el informe:
servicios en contenedores orquestados con Kubernetes, acceso mediante Service,
escalado automático (HPA), monitoreo con panel y alertas, y recuperación ante fallas.

## Qué contiene

| Componente | Tipo | Función | Equivalente en la nube (AWS) |
|---|---|---|---|
| `gateway` | Deployment (2 réplicas) + Service NodePort | Punto de entrada: enruta `/api/*` y sirve la página de la tienda | CloudFront + Application Load Balancer |
| `catalogo-api` | Deployment + HPA (2 a 8) | Listado y ficha de productos con caché | Servicio en EKS |
| `pedidos-api` | Deployment + HPA (2 a 6) | Recibe pedidos y los encola | Servicio en EKS |
| `worker` | Deployment (2 réplicas) | Reserva stock y confirma pedidos | Servicio en EKS |
| `simulador-compras` | Deployment | Tráfico de un día normal (5 visitas/s) | Clientes reales |
| `redis` | Deployment | Cola de pedidos (stream) y caché | Amazon SQS + ElastiCache |
| `postgres` | StatefulSet + PVC | Productos y pedidos | Amazon RDS Multi-AZ |

Los tres servicios propios (`catalogo-api`, `pedidos-api`, `worker`) están en `services/`.

```
Cliente ──► gateway (NodePort 30080)
              ├─ GET  /api/productos ─► catalogo-api ─► Redis (caché) / PostgreSQL
              └─ POST /api/pedidos   ─► pedidos-api  ─► Redis (stream) ─► worker ─► PostgreSQL (stock y pedido)
                 GET  /api/pedidos/{id} ◄── estado del pedido (EN_COLA → CONFIRMADO o RECHAZADO_SIN_STOCK)
```

## Estructura del repositorio

```
kind/cluster.yaml        Clúster local de 3 nodos con puertos publicados
services/                Código y Dockerfile de los 3 servicios
db/esquema.sql           Esquema y 48 productos de prueba (fotos del catálogo de DummyJSON)
k8s/                     Manifiestos de la aplicación (se aplican en orden numérico)
monitoring/              Valores de Helm, ServiceMonitor, alertas y panel de Grafana
pruebas/                 Prueba de carga (k6), pruebas de falla y de consistencia de stock
scripts/                 Despliegue automático (bash y PowerShell)
evidencias/              Capturas y registros de las pruebas
```

## Requisitos

- Docker Desktop (o Docker Engine) con al menos 4 CPU y 6 GB de RAM asignados
- [kind](https://kind.sigs.k8s.io/), [kubectl](https://kubernetes.io/docs/tasks/tools/) y [Helm](https://helm.sh/)

En Windows se pueden instalar con `winget install Kubernetes.kind Kubernetes.kubectl Helm.Helm`.

## Despliegue

Con un solo comando:

```bash
./scripts/desplegar.sh            # Linux, macOS, WSL o Git Bash
.\scripts\desplegar.ps1           # Windows PowerShell
```

O paso a paso:

```bash
# 1. Clúster
kind create cluster --config kind/cluster.yaml

# 2. Imágenes (se construyen y se cargan en los nodos de kind)
docker build -t tienda/catalogo-api:1.0 services/catalogo-api
docker build -t tienda/pedidos-api:1.0  services/pedidos-api
docker build -t tienda/worker:1.0       services/worker
kind load docker-image tienda/catalogo-api:1.0 tienda/pedidos-api:1.0 tienda/worker:1.0 --name tienda

# 3. metrics-server (lo necesita el HPA); ver el parche para kind en scripts/desplegar.sh
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# 4. Monitoreo
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm upgrade --install monitoreo prometheus-community/kube-prometheus-stack \
  --namespace monitoring --create-namespace -f monitoring/values-kube-prometheus-stack.yaml --wait

# 5. Aplicación
kubectl apply -f k8s/
kubectl apply -f monitoring/servicemonitor.yaml -f monitoring/alertas.yaml -f monitoring/dashboard-configmap.yaml
```

Verificación:

```bash
kubectl -n tienda get pods,svc,hpa -o wide
```

| Qué | Dirección |
|---|---|
| Tienda (página web) | http://localhost:8080 |
| API | http://localhost:8080/api/productos |
| Grafana (admin / tienda-demo) | http://localhost:3000 → panel "Tienda en campaña - prototipo" |
| Prometheus (alertas) | http://localhost:9090/alerts |

## Demostración 1: escalado automático en la apertura de una campaña (HPA)

```bash
kubectl apply -f pruebas/carga-k6.yaml          # sube de golpe a 150 usuarios virtuales durante 4,5 min
kubectl -n tienda get hpa -w                    # en otra terminal: ver cómo suben las réplicas
kubectl -n tienda logs -f job/carga-k6          # resumen de k6 al terminar
```

Qué se debe observar:

1. El uso de CPU de `catalogo-api` supera el objetivo de 60 %.
2. El HPA aumenta las réplicas de 2 hasta un máximo de 8 (2 Pods cada 30 s).
3. Al terminar la carga, tras 2 minutos de estabilización, las réplicas vuelven a 2.
4. Si llega al máximo durante 2 minutos, se dispara la alerta `HPAEnElMaximo`.

Para repetir la prueba: `kubectl -n tienda delete job carga-k6` y volver a aplicar.
Si la PC es muy potente y no escala, sube `USUARIOS_PICO` en `pruebas/carga-k6.yaml`.

## Demostración 2: recuperación ante la caída de un Pod

```bash
./pruebas/falla-pod.sh
```

En PowerShell, de forma manual:

```powershell
kubectl -n tienda get pods -l app=catalogo-api -o wide
kubectl -n tienda delete pod <nombre-del-pod>
kubectl -n tienda get pods -l app=catalogo-api -w
```

El Deployment crea un Pod nuevo de inmediato y la tienda sigue respondiendo con la otra
réplica (el dato "Atendido por" cambia de Pod). En Grafana, el panel "Réplicas
disponibles" baja y se recupera en segundos.

## Demostración 3: recuperación ante la caída de un nodo

```bash
./pruebas/falla-nodo.sh
```

De forma manual (apagar el worker que **no** tiene a `postgres-0`):

```powershell
kubectl -n tienda get pods -o wide            # identificar el nodo de postgres-0
docker stop tienda-worker2                    # apagar el otro worker
kubectl get nodes -w                          # pasa a NotReady en unos 40 s
kubectl -n tienda get pods -o wide -w         # 30 s después los Pods se recrean en el otro nodo
docker start tienda-worker2                   # restaurar
```

Se disparan las alertas `NodoNoDisponible` y `ReplicasInsuficientes`.

## Demostración 4: la cola protege las ventas

```bash
kubectl -n tienda scale deployment worker --replicas=0     # se detiene la confirmación de pedidos
# La tienda sigue aceptando compras (HTTP 202) y el pedido queda EN_COLA.
# En Grafana, "Cola de pedidos": los pendientes crecen.
kubectl -n tienda scale deployment worker --replicas=2     # los workers vacían la cola
```

Ningún pedido se pierde: queda retenido en el stream hasta que un worker lo confirma.

## Demostración 5: oferta relámpago sin sobreventa

```bash
kubectl -n tienda scale deployment simulador-compras --replicas=0
./pruebas/oferta-relampago.sh          # 200 compradores simultáneos sobre un producto con 50 unidades
kubectl -n tienda scale deployment simulador-compras --replicas=1
```

Resultado esperado: 50 pedidos `CONFIRMADO`, 150 `RECHAZADO_SIN_STOCK` y stock final 0.
El stock nunca queda negativo aunque dos workers procesen pedidos al mismo tiempo.

## Evidencias

Guardar en `evidencias/` las capturas y registros indicados en `evidencias/README.md`.

## Limitaciones del prototipo

- Redis y PostgreSQL tienen una sola instancia: son puntos únicos de falla aceptados solo
  en el prototipo. En la arquitectura en la nube se reemplazan por servicios administrados
  con réplica en otra zona de disponibilidad.
- La contraseña de la base de datos está en un Secret de demostración dentro del repositorio.
- No hay TLS, autenticación ni pago; en la nube los aportan el balanceador, AWS WAF,
  el servicio de cuentas y la pasarela de pagos externa.

## Limpieza

```bash
kind delete cluster --name tienda
```
