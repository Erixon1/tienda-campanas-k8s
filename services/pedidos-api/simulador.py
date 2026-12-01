"""Simulador de compradores: trafico normal de un dia sin campana.

Se ejecuta con la misma imagen del pedidos-api (ver k8s/23-simulador-compras.yaml).
Cada ciclo navega el catalogo, abre fichas de producto y, a veces, compra.
"""
import json
import os
import random
import time
import urllib.error
import urllib.request

BASE = os.getenv("BASE_URL", "http://gateway")
TOTAL_PRODUCTOS = int(os.getenv("TOTAL_PRODUCTOS", "48"))
VISITAS_POR_SEGUNDO = float(os.getenv("VISITAS_POR_SEGUNDO", "5"))
PROBABILIDAD_COMPRA = float(os.getenv("PROBABILIDAD_COMPRA", "0.05"))


def pedir(ruta: str, cuerpo: dict | None = None) -> None:
    datos = json.dumps(cuerpo).encode() if cuerpo else None
    peticion = urllib.request.Request(
        BASE + ruta, data=datos, headers={"Content-Type": "application/json"},
        method="POST" if cuerpo else "GET",
    )
    urllib.request.urlopen(peticion, timeout=3).read()


def main() -> None:
    print(f"Simulando {VISITAS_POR_SEGUNDO} visitas/s hacia {BASE}", flush=True)
    errores = 0
    while True:
        inicio = time.time()
        producto = random.randint(1, TOTAL_PRODUCTOS)
        try:
            pedir(f"/api/productos?pagina={random.randint(1, 4)}")
            pedir(f"/api/productos/{producto}")
            if random.random() < PROBABILIDAD_COMPRA:
                pedir("/api/pedidos", {"cliente": f"cliente-{random.randint(1, 5000)}",
                                       "producto_id": producto, "cantidad": 1})
        except (urllib.error.URLError, OSError):
            errores += 1
            if errores % 20 == 1:
                print(f"{errores} visitas fallidas acumuladas", flush=True)
        time.sleep(max(0.0, 1 / VISITAS_POR_SEGUNDO - (time.time() - inicio)))


if __name__ == "__main__":
    main()
