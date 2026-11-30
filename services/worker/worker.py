"""worker: procesa los pedidos de la cola (reserva de stock y confirmacion).

- Lee del stream de Redis con un grupo de consumidores: varias replicas se
  reparten los pedidos.
- Cada pedido se procesa en una transaccion de PostgreSQL: se descuenta el stock
  solo si alcanza y se registra el pedido como CONFIRMADO o RECHAZADO.
- Es idempotente: si un Pod muere antes de confirmar el mensaje (XACK), otro lo
  reclama (XAUTOCLAIM) y, como el id del pedido es clave primaria, no se vuelve
  a descontar stock. Ningun pedido se pierde ni se cobra dos veces.
"""
import json
import os
import signal
import socket
import time

import psycopg2
import redis
from prometheus_client import Counter, Gauge, start_http_server

POD = socket.gethostname()
REDIS_URL = os.getenv("REDIS_URL", "redis://redis:6379/0")
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://tienda:tienda@postgres:5432/tienda")
STREAM = os.getenv("STREAM_PEDIDOS", "pedidos")
GRUPO = os.getenv("GRUPO_CONSUMIDORES", "workers")
LOTE = int(os.getenv("TAMANO_LOTE", "50"))
RECLAMAR_MS = int(os.getenv("RECLAMAR_TRAS_MS", "30000"))
TTL_ESTADO = int(os.getenv("TTL_ESTADO_SEGUNDOS", "86400"))
PUERTO_METRICAS = int(os.getenv("PUERTO_METRICAS", "9100"))

PROCESADOS = Counter("tienda_pedidos_procesados_total", "Pedidos procesados", ["resultado"])
ERRORES = Counter("tienda_worker_errores_total", "Errores del worker", ["origen"])
PENDIENTES = Gauge("tienda_cola_pendientes", "Pedidos en cola aun sin procesar")

activo = True


def detener(*_):
    global activo
    activo = False


signal.signal(signal.SIGTERM, detener)
signal.signal(signal.SIGINT, detener)


def conectar_redis() -> redis.Redis:
    return redis.Redis.from_url(REDIS_URL, decode_responses=True, socket_timeout=5)


def conectar_pg():
    conexion = psycopg2.connect(DATABASE_URL, connect_timeout=3)
    conexion.autocommit = False
    return conexion


def asegurar_grupo(r: redis.Redis) -> None:
    try:
        r.xgroup_create(STREAM, GRUPO, id="0", mkstream=True)
    except redis.ResponseError as exc:
        if "BUSYGROUP" not in str(exc):
            raise


def medir_cola(r: redis.Redis) -> None:
    for grupo in r.xinfo_groups(STREAM):
        if grupo["name"] == GRUPO:
            PENDIENTES.set((grupo.get("lag") or 0) + grupo.get("pending", 0))


def procesar(pg, m: dict) -> tuple[str, float]:
    """Devuelve (estado, total). Una transaccion por pedido."""
    producto_id, cantidad = int(m["producto_id"]), int(m["cantidad"])
    with pg.cursor() as cur:
        # Idempotencia: si el pedido ya existe, se devuelve su resultado anterior.
        cur.execute("SELECT estado, total::float FROM pedidos WHERE id = %s", (m["id"],))
        previo = cur.fetchone()
        if previo:
            pg.rollback()
            return previo[0], previo[1]

        cur.execute(
            """UPDATE productos SET stock = stock - %s
               WHERE id = %s AND stock >= %s
               RETURNING round(precio * (1 - descuento / 100.0), 2)::float""",
            (cantidad, producto_id, cantidad),
        )
        fila = cur.fetchone()
        estado = "CONFIRMADO" if fila else "RECHAZADO_SIN_STOCK"
        total = round(fila[0] * cantidad, 2) if fila else 0.0
        cur.execute(
            """INSERT INTO pedidos (id, cliente, producto_id, cantidad, total, estado)
               VALUES (%s, %s, %s, %s, %s, %s)""",
            (m["id"], m["cliente"], producto_id, cantidad, total, estado),
        )
    pg.commit()
    return estado, total


def atender(r: redis.Redis, pg, mensajes: list[tuple[str, dict]]) -> None:
    for id_mensaje, m in mensajes:
        estado, total = procesar(pg, m)
        tuberia = r.pipeline(transaction=False)
        tuberia.setex(f"pedido:{m['id']}", TTL_ESTADO, json.dumps(
            {"id": m["id"], "estado": estado, "total": total, "procesado_por": POD}))
        if estado == "CONFIRMADO":
            tuberia.delete(f"producto:{m['producto_id']}")  # la ficha en cache ya no refleja el stock
        tuberia.xack(STREAM, GRUPO, id_mensaje)
        tuberia.execute()
        PROCESADOS.labels(estado.lower()).inc()


def main() -> None:
    start_http_server(PUERTO_METRICAS)
    print(f"worker {POD} iniciado; metricas en :{PUERTO_METRICAS}", flush=True)
    r, pg = None, None
    ultimo_reclamo = 0.0
    while activo:
        try:
            if r is None:
                r = conectar_redis()
                asegurar_grupo(r)
            if pg is None or pg.closed:
                pg = conectar_pg()

            mensajes: list[tuple[str, dict]] = []
            # Cada 10 s se reclaman pedidos que otro consumidor dejo sin confirmar.
            if time.time() - ultimo_reclamo > 10:
                ultimo_reclamo = time.time()
                reclamados = r.xautoclaim(STREAM, GRUPO, POD, min_idle_time=RECLAMAR_MS, count=LOTE)
                mensajes.extend((i, c) for i, c in reclamados[1] if c)
                medir_cola(r)

            if not mensajes:
                respuesta = r.xreadgroup(GRUPO, POD, {STREAM: ">"}, count=LOTE, block=2000)
                for _, entradas in respuesta or []:
                    mensajes.extend(entradas)

            if mensajes:
                atender(r, pg, mensajes)
        except redis.RedisError as exc:
            ERRORES.labels("redis").inc()
            print(f"redis: {exc}; reintentando en 2 s", flush=True)
            r = None
            time.sleep(2)
        except psycopg2.Error as exc:
            ERRORES.labels("postgres").inc()
            print(f"postgres: {exc}; reintentando en 2 s", flush=True)
            try:
                pg.close()
            except Exception:
                pass
            pg = None
            time.sleep(2)
    print("worker detenido de forma ordenada", flush=True)


if __name__ == "__main__":
    main()
