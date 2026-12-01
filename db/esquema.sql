-- Esquema y datos de prueba. Es el mismo contenido del ConfigMap postgres-init
-- (k8s/11-postgres.yaml); se deja aqui para ejecutarlo fuera de Kubernetes.
CREATE TABLE IF NOT EXISTS productos (
    id          INTEGER PRIMARY KEY,
    nombre      TEXT NOT NULL,
    marca       TEXT NOT NULL,
    categoria   TEXT NOT NULL,
    descripcion TEXT NOT NULL,
    imagen      TEXT NOT NULL,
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

-- 48 productos. Los 5 primeros son ofertas flash con solo 50 unidades: sirven
-- para demostrar que el stock nunca queda negativo. Las fotos provienen del
-- catalogo de demostracion de DummyJSON y se cargan desde su CDN.
INSERT INTO productos (id, nombre, marca, categoria, descripcion, imagen, precio, descuento, en_oferta, stock)
SELECT id, nombre, marca, categoria, descripcion,
       'https://cdn.dummyjson.com/product-images/' || ruta || '/thumbnail.webp',
       precio, descuento, descuento > 0, CASE WHEN id <= 5 THEN 50 ELSE 100000 END
FROM (VALUES
  (1,  'iPhone 13 Pro 128 GB',                    'Apple',            'Tecnología', 'Pantalla Super Retina XDR de 6.1 pulgadas con ProMotion, chip A15 Bionic y triple cámara de 12 MP.', 'smartphones/iphone-13-pro', 4299.90, 50),
  (2,  'AirPods Max plata',                       'Apple',            'Tecnología', 'Audífonos supraaurales con cancelación activa de ruido, audio espacial y hasta 20 horas de batería.', 'mobile-accessories/apple-airpods-max-silver', 2499.90, 50),
  (3,  'MacBook Pro 14" gris espacial',           'Apple',            'Tecnología', 'Pantalla Liquid Retina XDR de 14.2 pulgadas, 16 GB de memoria unificada y 512 GB de SSD.', 'laptops/apple-macbook-pro-14-inch-space-grey', 8999.90, 50),
  (4,  'Air Jordan 1 rojo y negro',               'Nike',             'Moda',       'Zapatillas de caña alta en cuero con unidad Air en el talón y suela de goma.', 'mens-shoes/nike-air-jordan-1-red-and-black', 899.90, 50),
  (5,  'Galaxy Tab S8+ gris',                     'Samsung',          'Tecnología', 'Tablet con pantalla Super AMOLED de 12.4 pulgadas, S Pen incluido y 128 GB de almacenamiento.', 'tablets/samsung-galaxy-tab-s8-plus-grey', 3699.90, 50),
  (6,  'Galaxy S10 128 GB',                       'Samsung',          'Tecnología', 'Pantalla Dynamic AMOLED de 6.1 pulgadas, triple cámara y lector de huella ultrasónico.', 'smartphones/samsung-galaxy-s10', 1899.90, 20),
  (7,  'iPhone X 64 GB',                          'Apple',            'Tecnología', 'Pantalla Super Retina de 5.8 pulgadas, Face ID y doble cámara de 12 MP.', 'smartphones/iphone-x', 1599.90, 0),
  (8,  'F19 Pro+ 5G',                             'Oppo',             'Tecnología', 'Pantalla AMOLED de 6.4 pulgadas, cuádruple cámara de 48 MP y carga rápida de 50 W.', 'smartphones/oppo-f19-pro-plus', 1299.90, 15),
  (9,  'X21 128 GB',                              'Vivo',             'Tecnología', 'Pantalla AMOLED de 6.28 pulgadas con lector de huella en pantalla y doble cámara.', 'smartphones/vivo-x21', 999.90, 0),
  (10, 'Zenbook Pro Duo',                         'Asus',             'Tecnología', 'Laptop con doble pantalla táctil, procesador Intel Core i9 y gráficos NVIDIA GeForce RTX.', 'laptops/asus-zenbook-pro-dual-screen-laptop', 7499.90, 20),
  (11, 'MateBook X Pro',                          'Huawei',           'Tecnología', 'Ultraportátil con pantalla táctil 3K de 13.9 pulgadas y cuerpo de aluminio.', 'laptops/huawei-matebook-x-pro', 5299.90, 0),
  (12, 'Yoga 920',                                'Lenovo',           'Tecnología', 'Convertible 2 en 1 de 13.9 pulgadas con bisagra de 360 grados y lápiz activo.', 'laptops/lenovo-yoga-920', 3899.90, 15),
  (13, 'XPS 13 9300',                             'Dell',             'Tecnología', 'Laptop de 13.4 pulgadas con borde InfinityEdge, Intel Core i7 y 16 GB de RAM.', 'laptops/new-dell-xps-13-9300-laptop', 5799.90, 0),
  (14, 'iPad mini 2021 blanco estelar',           'Apple',            'Tecnología', 'Pantalla Liquid Retina de 8.3 pulgadas, chip A15 Bionic y compatibilidad con Apple Pencil.', 'tablets/ipad-mini-2021-starlight', 2599.90, 10),
  (15, 'AirPods',                                 'Apple',            'Tecnología', 'Audífonos inalámbricos con estuche de carga y conexión automática con tus dispositivos.', 'mobile-accessories/apple-airpods', 699.90, 20),
  (16, 'Flex inalámbricos',                       'Beats',            'Tecnología', 'Audífonos intraurales con chip W1, auriculares magnéticos y 12 horas de batería.', 'mobile-accessories/beats-flex-wireless-earphones', 299.90, 0),
  (17, 'Watch Series 4 dorado',                   'Apple',            'Tecnología', 'Reloj inteligente con caja de aluminio de 40 mm, electrocardiograma y detección de caídas.', 'mobile-accessories/apple-watch-series-4-gold', 1199.90, 25),
  (18, 'HomePod mini gris espacial',              'Apple',            'Tecnología', 'Parlante inteligente con sonido de 360 grados y control por voz con Siri.', 'mobile-accessories/apple-homepod-mini-cosmic-grey', 449.90, 0),
  (19, 'Licuadora de vaso 1.5 L',                 'Kallpa Home',      'Hogar',      'Motor de 700 W, vaso de vidrio templado y cuchillas de acero inoxidable.', 'kitchen-accessories/boxed-blender', 289.90, 20),
  (20, 'Horno microondas 25 L',                   'Kallpa Home',      'Hogar',      'Potencia de 900 W, 10 niveles de cocción y función descongelar por peso.', 'kitchen-accessories/microwave-oven', 449.90, 15),
  (21, 'Cocina eléctrica de 2 hornillas',         'Kallpa Home',      'Hogar',      'Placas de hierro fundido con control de temperatura independiente.', 'kitchen-accessories/electric-stove', 329.90, 0),
  (22, 'Batidora de mano',                        'Kallpa Home',      'Hogar',      'Batidora de inmersión de 400 W con dos velocidades y pie desmontable.', 'kitchen-accessories/hand-blender', 159.90, 0),
  (23, 'Wok de acero al carbono 32 cm',           'Kallpa Home',      'Hogar',      'Wok de fondo plano apto para cocinas a gas, eléctricas y de inducción.', 'kitchen-accessories/carbon-steel-wok', 119.90, 0),
  (24, 'Olla de acero con tapa de vidrio',        'Kallpa Home',      'Hogar',      'Olla de acero inoxidable de 5 L con fondo difusor y tapa templada.', 'kitchen-accessories/silver-pot-with-glass-cap', 139.90, 10),
  (25, 'Sartén antiadherente 28 cm',              'Kallpa Home',      'Hogar',      'Recubrimiento antiadherente libre de PFOA y mango ergonómico.', 'kitchen-accessories/pan', 89.90, 0),
  (26, 'Lámpara de mesa',                         'Kallpa Home',      'Hogar',      'Lámpara de escritorio con pantalla de tela y base metálica.', 'home-decoration/table-lamp', 179.90, 0),
  (27, 'Maceta decorativa con planta',            'Kallpa Home',      'Hogar',      'Maceta de cerámica con planta artificial para interiores.', 'home-decoration/plant-pot', 69.90, 0),
  (28, 'Mesa de noche de cerezo africano',        'Kallpa Home',      'Hogar',      'Velador de madera maciza con cajón y repisa inferior.', 'furniture/bedside-table-african-cherry', 599.90, 20),
  (29, 'Sofá de tres cuerpos',                    'Annibale Colombo', 'Hogar',      'Sofá tapizado en tela con estructura de madera y cojines de espuma de alta densidad.', 'furniture/annibale-colombo-sofa', 6999.90, 0),
  (30, 'Silla ejecutiva Saarinen',                'Knoll',            'Hogar',      'Silla de diseño clásico con asiento acolchado y base giratoria.', 'furniture/knoll-saarinen-executive-conference-chair', 2899.90, 10),
  (31, 'Future Rider',                            'Puma',             'Moda',       'Zapatillas urbanas con mediasuela de espuma y capellada de gamuza y nylon.', 'mens-shoes/puma-future-rider-trainers', 349.90, 30),
  (32, 'Submariner',                              'Rolex',            'Moda',       'Reloj de buceo en acero Oystersteel con bisel giratorio unidireccional.', 'mens-watches/rolex-submariner-watch', 45999.90, 0),
  (33, 'Master Collection',                       'Longines',         'Moda',       'Reloj automático con caja de acero de 40 mm y correa de cuero.', 'mens-watches/longines-master-collection', 9899.90, 0),
  (34, 'Datejust',                                'Rolex',            'Moda',       'Reloj automático con caja de 41 mm, bisel estriado y brazalete Jubilee.', 'mens-watches/rolex-datejust', 38999.90, 0),
  (35, 'Cartera de cuero',                        'Prada',            'Moda',       'Cartera de cuero saffiano con asa superior y correa desmontable.', 'womens-bags/prada-women-bag', 7499.90, 0),
  (36, 'Mochila de cuero sintético blanca',       'Kallpa',           'Moda',       'Mochila urbana con compartimento acolchado para laptop de hasta 14 pulgadas.', 'womens-bags/white-faux-leather-backpack', 199.90, 25),
  (37, 'Lentes de sol clásicos',                  'Kallpa',           'Moda',       'Montura metálica y lunas con protección UV400.', 'sunglasses/classic-sun-glasses', 149.90, 0),
  (38, 'Lentes de sol negros',                    'Kallpa',           'Moda',       'Montura de acetato y lunas polarizadas con protección UV400.', 'sunglasses/black-sun-glasses', 129.90, 20),
  (39, 'Reloj dorado para dama',                  'Kallpa',           'Moda',       'Reloj de cuarzo con caja dorada de 32 mm y brazalete metálico.', 'womens-watches/watch-gold-for-women', 399.90, 15),
  (40, 'Raqueta de tenis',                        'Kallpa Sport',     'Deportes',   'Raqueta de grafito de 300 g con cabeza de 100 pulgadas cuadradas.', 'sports-accessories/tennis-racket', 459.90, 20),
  (41, 'Tubo de pelotas de tenis',                'Kallpa Sport',     'Deportes',   'Tubo de 3 pelotas presurizadas para todo tipo de cancha.', 'sports-accessories/tennis-ball', 39.90, 0),
  (42, 'Pelota de básquet n.° 7',                 'Kallpa Sport',     'Deportes',   'Pelota de caucho con agarre texturizado para interior y exterior.', 'sports-accessories/basketball', 119.90, 0),
  (43, 'Pelota de fútbol n.° 5',                  'Kallpa Sport',     'Deportes',   'Pelota cosida a máquina con cámara de butilo.', 'sports-accessories/football', 99.90, 15),
  (44, 'Pelota de vóley',                         'Kallpa Sport',     'Deportes',   'Pelota de cuero sintético con 18 paneles, tamaño oficial.', 'sports-accessories/volleyball', 89.90, 0),
  (45, 'Guante de béisbol',                       'Kallpa Sport',     'Deportes',   'Guante de cuero de 11.5 pulgadas para jugador de cuadro.', 'sports-accessories/baseball-glove', 159.90, 0),
  (46, 'Bate de béisbol de aluminio',             'Kallpa Sport',     'Deportes',   'Bate de aluminio de 32 pulgadas con mango antideslizante.', 'sports-accessories/metal-baseball-bat', 189.90, 10),
  (47, 'Palo de golf de hierro',                  'Kallpa Sport',     'Deportes',   'Hierro 7 con cabeza de acero inoxidable y varilla de grafito.', 'sports-accessories/iron-golf', 699.90, 0),
  (48, 'Spikes de béisbol',                       'Nike',             'Deportes',   'Calzado con tacos moldeados y capellada sintética ligera.', 'mens-shoes/nike-baseball-cleats', 379.90, 0)
) AS v (id, nombre, marca, categoria, descripcion, ruta, precio, descuento)
ON CONFLICT (id) DO NOTHING;
