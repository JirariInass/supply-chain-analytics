-- =====================================================================
-- Schéma "live" : données du streaming supply chain
-- Exécuté automatiquement par PostgreSQL à la première création du volume
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS live;

-- ---------- Dimensions ------------------------------------------------
CREATE TABLE live.dim_warehouse (
    warehouse_id   SMALLINT PRIMARY KEY,
    city           TEXT NOT NULL,
    region         TEXT NOT NULL
);

INSERT INTO live.dim_warehouse (warehouse_id, city, region) VALUES
    (1, 'Casablanca', 'Casablanca-Settat'),
    (2, 'Tanger',     'Tanger-Tétouan-Al Hoceïma'),
    (3, 'Marrakech',  'Marrakech-Safi');

CREATE TABLE live.dim_product (
    product_id     INT PRIMARY KEY,
    product_name   TEXT NOT NULL,
    category       TEXT NOT NULL,
    reorder_point  INT  NOT NULL      -- seuil d'alerte de rupture
);

INSERT INTO live.dim_product (product_id, product_name, category, reorder_point) VALUES
    (101, 'Huile d''olive 1L',      'Épicerie',     80),
    (102, 'Couscous 1kg',           'Épicerie',     120),
    (103, 'Thé vert 500g',          'Épicerie',     60),
    (104, 'Eau minérale 1,5L x6',   'Boissons',     200),
    (105, 'Jus d''orange 1L',       'Boissons',     90),
    (106, 'Détergent liquide 3L',   'Entretien',    50),
    (107, 'Papier toilette x12',    'Entretien',    100),
    (108, 'Yaourt nature x4',       'Frais',        150),
    (109, 'Lait UHT 1L x6',         'Frais',        180),
    (110, 'Riz 5kg',                'Épicerie',     70);

-- ---------- Table de faits : événements en continu -------------------
CREATE TABLE live.fact_events (
    event_id      UUID PRIMARY KEY,                 -- sert à la déduplication (idempotence)
    event_time    TIMESTAMPTZ NOT NULL,             -- heure de l'événement (source)
    event_type    TEXT NOT NULL
                  CHECK (event_type IN ('ORDER_CREATED','ORDER_SHIPPED','ORDER_DELIVERED','STOCK_UPDATE')),
    order_id      TEXT,
    product_id    INT      NOT NULL REFERENCES live.dim_product(product_id),
    warehouse_id  SMALLINT NOT NULL REFERENCES live.dim_warehouse(warehouse_id),
    quantity      INT,
    stock_level   INT,                              -- renseigné pour STOCK_UPDATE
    promised_at   TIMESTAMPTZ,                      -- date de livraison promise
    delivered_at  TIMESTAMPTZ,                      -- date de livraison réelle
    is_late       BOOLEAN,                          -- renseigné pour ORDER_DELIVERED
    ingested_at   TIMESTAMPTZ NOT NULL DEFAULT now()  -- heure d'arrivée en base
);

CREATE INDEX idx_fact_events_time      ON live.fact_events (event_time DESC);
CREATE INDEX idx_fact_events_type_time ON live.fact_events (event_type, event_time DESC);
CREATE INDEX idx_fact_events_wh_prod   ON live.fact_events (warehouse_id, product_id, event_time DESC);

-- ---------- Dead letter : messages invalides --------------------------
CREATE TABLE live.dead_letter (
    id           BIGSERIAL PRIMARY KEY,
    received_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    raw_message  TEXT,
    error        TEXT
);

-- ---------- Vues KPI pour Power BI ------------------------------------
-- 1) KPI glissants sur les 15 dernières minutes, par entrepôt
CREATE OR REPLACE VIEW live.vw_kpi_15min AS
SELECT
    w.warehouse_id,
    w.city,
    COUNT(*) FILTER (WHERE e.event_type = 'ORDER_CREATED')   AS orders_created,
    COUNT(*) FILTER (WHERE e.event_type = 'ORDER_DELIVERED') AS orders_delivered,
    COUNT(*) FILTER (WHERE e.event_type = 'ORDER_DELIVERED' AND e.is_late) AS orders_late,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE e.event_type = 'ORDER_DELIVERED' AND e.is_late)
        / NULLIF(COUNT(*) FILTER (WHERE e.event_type = 'ORDER_DELIVERED'), 0), 1
    ) AS late_rate_pct,
    now() AS computed_at
FROM live.dim_warehouse w
LEFT JOIN live.fact_events e
       ON e.warehouse_id = w.warehouse_id
      AND e.event_time >= now() - INTERVAL '15 minutes'
GROUP BY w.warehouse_id, w.city;

-- 2) Dernier niveau de stock connu par produit/entrepôt + alerte de rupture
CREATE OR REPLACE VIEW live.vw_stock_alerts AS
WITH last_stock AS (
    SELECT DISTINCT ON (warehouse_id, product_id)
           warehouse_id, product_id, stock_level, event_time
    FROM live.fact_events
    WHERE event_type = 'STOCK_UPDATE'
    ORDER BY warehouse_id, product_id, event_time DESC
)
SELECT
    w.city,
    p.product_name,
    p.category,
    s.stock_level,
    p.reorder_point,
    CASE
        WHEN s.stock_level = 0                THEN 'RUPTURE'
        WHEN s.stock_level <= p.reorder_point THEN 'ALERTE'
        ELSE 'OK'
    END AS stock_status,
    s.event_time AS last_update
FROM last_stock s
JOIN live.dim_product   p ON p.product_id   = s.product_id
JOIN live.dim_warehouse w ON w.warehouse_id = s.warehouse_id;

-- 3) Latence d'ingestion (santé du pipeline) : écart entre événement et arrivée en base
CREATE OR REPLACE VIEW live.vw_pipeline_health AS
SELECT
    COUNT(*)                                                     AS events_last_5min,
    ROUND(AVG(EXTRACT(EPOCH FROM (ingested_at - event_time)))::numeric, 2) AS avg_latency_sec,
    MAX(ingested_at)                                             AS last_ingested_at
FROM live.fact_events
WHERE ingested_at >= now() - INTERVAL '5 minutes';
