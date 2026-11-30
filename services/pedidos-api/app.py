"""pedidos-api: recibe los pedidos y los encola.

Patron aplicado: desacoplamiento mediante colas (queue-based load leveling).
En la apertura de una campana llegan muchos pedidos a la vez. El servicio no
toca la base de datos: valida el pedido, lo publica en un stream de Redis y
responde de inmediato con un identificador. El worker confirma el pedido a su
propio ritmo y el cliente consulta el estado con ese identificador.
"""
import json
import os
import socket
import time
import uuid

import redis
from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from pydantic import BaseModel, Field

SERVICIO = "pedidos-api"
POD = socket.gethostname()
REDIS_URL = os.getenv("REDIS_URL", "redis://redis:6379/0")
STREAM = os.getenv("STREAM_PEDIDOS", "pedidos")
STREAM_MAXLEN = int(os.getenv("STREAM_MAXLEN", "200000"))
TTL_ESTADO = int(os.getenv("TTL_ESTADO_SEGUNDOS", "86400"))

r = redis.Redis.from_url(
    REDIS_URL, decode_responses=True, socket_timeout=2, socket_connect_timeout=2
)

PETICIONES = Counter(
    "http_requests_total", "Peticiones HTTP", ["servicio", "metodo", "ruta", "estado"]
)
LATENCIA = Histogram(
    "http_request_duration_seconds", "Latencia HTTP", ["servicio", "ruta"],
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5),
)
ENCOLADOS = Counter("tienda_pedidos_encolados_total", "Pedidos recibidos y encolados")

app = FastAPI(title="pedidos-api", version="1.0")


class NuevoPedido(BaseModel):
    cliente: str = Field(min_length=2, max_length=80)
    producto_id: int = Field(ge=1)
    cantidad: int = Field(ge=1, le=10)


@app.middleware("http")
async def medir(request: Request, call_next):
    inicio = time.perf_counter()
    estado = 500
    try:
        respuesta = await call_next(request)
        estado = respuesta.status_code
        return respuesta
    finally:
        ruta = getattr(request.scope.get("route"), "path", "otra")
        PETICIONES.labels(SERVICIO, request.method, ruta, str(estado)).inc()
        LATENCIA.labels(SERVICIO, ruta).observe(time.perf_counter() - inicio)


@app.get("/healthz")
def healthz():
    """Liveness: el proceso responde."""
    return {"estado": "ok", "pod": POD}


@app.get("/readyz")
def readyz():
    """Readiness: solo recibe trafico si puede encolar."""
    try:
        r.ping()
    except redis.RedisError as exc:
        raise HTTPException(status_code=503, detail=f"redis no disponible: {exc}")
    return {"estado": "listo", "pod": POD}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.post("/api/pedidos", status_code=202)
def crear_pedido(p: NuevoPedido):
    pedido_id = str(uuid.uuid4())
    pedido = {
        "id": pedido_id,
        "cliente": p.cliente,
        "producto_id": p.producto_id,
        "cantidad": p.cantidad,
        "ts": time.time(),
    }
    try:
        tuberia = r.pipeline(transaction=True)
        tuberia.setex(f"pedido:{pedido_id}", TTL_ESTADO, json.dumps({"id": pedido_id, "estado": "EN_COLA"}))
        tuberia.xadd(STREAM, pedido, maxlen=STREAM_MAXLEN, approximate=True)
        tuberia.execute()
    except redis.RedisError as exc:
        # La cola no esta disponible: el cliente debe reintentar; no se pierde dinero ni stock.
        raise HTTPException(status_code=503, detail=f"cola no disponible: {exc}")
    ENCOLADOS.inc()
    return {"id": pedido_id, "estado": "EN_COLA", "atendido_por": POD}


@app.get("/api/pedidos/{pedido_id}")
def consultar_pedido(pedido_id: str):
    try:
        dato = r.get(f"pedido:{pedido_id}")
    except redis.RedisError as exc:
        raise HTTPException(status_code=503, detail=f"estado no disponible: {exc}")
    if dato is None:
        raise HTTPException(status_code=404, detail="pedido no encontrado")
    return {"pedido": json.loads(dato), "atendido_por": POD}
