-- Esquema y datos de prueba. Es el mismo contenido del ConfigMap postgres-init
-- (k8s/11-postgres.yaml); se deja aqui para ejecutarlo fuera de Kubernetes.
CREATE TABLE IF NOT EXISTS productos (
    id          INTEGER PRIMARY KEY,
    nombre      TEXT NOT NULL,
    categoria   TEXT NOT NULL,
    descripcion TEXT NOT NULL,
    precio      NUMERIC(10, 2) NOT NULL,
    descuento   INTEGER NOT NULL DEFAULT 0 CHECK (descuento BETWEEN 0 AND 90),
    en_oferta   BOOLEAN NOT NULL DEFAULT FALSE,
    stock       INTEGER NOT NULL CHECK (stock >= 0)
);
CREATE INDEX IF NOT EXISTS idx_productos_categoria ON productos (categoria);

CREATE TABLE IF NOT EXISTS pedidos (
    id          UUID PRIMARY KEY,
    cliente     TEXT NOT NULL,
    producto_id INTEGER NOT NULL REFERENCES productos (id),
    cantidad    INTEGER NOT NULL CHECK (cantidad > 0),
    total       NUMERIC(12, 2) NOT NULL,
    estado      TEXT NOT NULL,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_pedidos_creado ON pedidos (creado_en DESC);

-- 200 productos de prueba. Los 5 primeros son "ofertas relampago" con solo
-- 50 unidades: sirven para demostrar que el stock nunca queda negativo.
INSERT INTO productos (id, nombre, categoria, descripcion, precio, descuento, en_oferta, stock)
SELECT n,
       (ARRAY['Audifonos','Televisor','Laptop','Licuadora','Zapatillas','Mochila','Smartwatch','Cafetera'])[n % 8 + 1] || ' modelo ' || n,
       (ARRAY['Tecnologia','Hogar','Moda','Deportes'])[n % 4 + 1],
       'Producto de demostracion numero ' || n,
       round((49 + (n * 37) % 2400)::numeric + 0.90, 2),
       CASE WHEN n <= 5 THEN 50 WHEN n % 3 = 0 THEN 20 ELSE 0 END,
       n <= 5 OR n % 3 = 0,
       CASE WHEN n <= 5 THEN 50 ELSE 100000 END
FROM generate_series(1, 200) AS n
ON CONFLICT (id) DO NOTHING;
