"""catalogo-api: listado y ficha de productos (el servicio mas consultado en campana).

Patrones aplicados:
- Cache-aside: el listado y la ficha se guardan unos segundos en Redis para no
  consultar PostgreSQL en cada visita (lectura intensiva y repetitiva).
- Degradacion controlada: si Redis no responde, se atiende desde PostgreSQL.
"""
import json
import os
import socket
import time
from contextlib import contextmanager

import psycopg2
import psycopg2.extras
import psycopg2.pool
import redis
from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

SERVICIO = "catalogo-api"
POD = socket.gethostname()
REDIS_URL = os.getenv("REDIS_URL", "redis://redis:6379/0")
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://tienda:tienda@postgres:5432/tienda")
CACHE_TTL = int(os.getenv("CACHE_TTL_SEGUNDOS", "15"))

r = redis.Redis.from_url(
    REDIS_URL, decode_responses=True, socket_timeout=1, socket_connect_timeout=1
)
_pool: psycopg2.pool.ThreadedConnectionPool | None = None

PETICIONES = Counter(
    "http_requests_total", "Peticiones HTTP", ["servicio", "metodo", "ruta", "estado"]
)
LATENCIA = Histogram(
    "http_request_duration_seconds", "Latencia HTTP", ["servicio", "ruta"],
    buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5),
)
CACHE = Counter("tienda_cache_total", "Resultados de la cache del catalogo", ["resultado"])

app = FastAPI(title="catalogo-api", version="1.0")


def pool() -> psycopg2.pool.ThreadedConnectionPool:
    global _pool
    if _pool is None:
        _pool = psycopg2.pool.ThreadedConnectionPool(1, 8, DATABASE_URL, connect_timeout=3)
    return _pool


@contextmanager
def cursor():
    conexion = pool().getconn()
    try:
        with conexion.cursor(cursor_factory=psycopg2.extras.RealDictCursor) as cur:
            yield cur
        conexion.commit()
    except psycopg2.Error:
        # Conexion rota (por ejemplo, reinicio de PostgreSQL): se descarta.
        pool().putconn(conexion, close=True)
        raise
    else:
        pool().putconn(conexion)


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
    """Readiness: necesita la base de datos; Redis es opcional (degradacion)."""
    try:
        with cursor() as cur:
            cur.execute("SELECT 1")
    except psycopg2.Error as exc:
        raise HTTPException(status_code=503, detail=f"base de datos no disponible: {exc}")
    return {"estado": "listo", "pod": POD}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


def con_cache(clave: str, consultar):
    """Cache-aside: lee de Redis; si no esta, consulta la base y lo guarda."""
    try:
        en_cache = r.get(clave)
        if en_cache:
            CACHE.labels("acierto").inc()
            return json.loads(en_cache)
        CACHE.labels("fallo").inc()
    except redis.RedisError:
        CACHE.labels("error").inc()
    dato = consultar()
    if dato is not None:
        try:
            r.setex(clave, CACHE_TTL, json.dumps(dato))
        except redis.RedisError:
            pass
    return dato


@app.get("/api/productos")
def listar_productos(categoria: str | None = None, pagina: int = 1, q: str | None = None):
    pagina = max(1, min(pagina, 500))
    q = (q or "").strip()[:60] or None
    patron = f"%{q}%" if q else None

    def consultar():
        with cursor() as cur:
            cur.execute(
                """SELECT id, nombre, marca, categoria, imagen, precio::float AS precio, stock,
                          en_oferta, descuento,
                          round(precio * (1 - descuento / 100.0), 2)::float AS precio_final
                   FROM productos
                   WHERE (%s::text IS NULL OR categoria = %s)
                     AND (%s::text IS NULL OR nombre ILIKE %s OR marca ILIKE %s)
                   ORDER BY en_oferta DESC, id
                   LIMIT 12 OFFSET %s""",
                (categoria, categoria, patron, patron, patron, (pagina - 1) * 12),
            )
            return [dict(f) for f in cur.fetchall()]

    clave = f"catalogo:{categoria or 'todas'}:{(q or '').lower()}:{pagina}"
    productos = con_cache(clave, consultar)
    return {"pagina": pagina, "productos": productos, "atendido_por": POD}


@app.get("/api/productos/{producto_id}")
def ver_producto(producto_id: int):
    def consultar():
        with cursor() as cur:
            cur.execute(
                """SELECT id, nombre, marca, categoria, descripcion, imagen, precio::float AS precio, stock,
                          en_oferta, descuento,
                          round(precio * (1 - descuento / 100.0), 2)::float AS precio_final
                   FROM productos WHERE id = %s""",
                (producto_id,),
            )
            fila = cur.fetchone()
            return dict(fila) if fila else None

    producto = con_cache(f"producto:{producto_id}", consultar)
    if producto is None:
        raise HTTPException(status_code=404, detail="producto no encontrado")
    return {"producto": producto, "atendido_por": POD}
