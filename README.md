# Supply Chain Analytics : batch + streaming

Analyse supply chain et logistique pour un distributeur marocain (entrepôts de Casablanca, Tanger et Marrakech) :
délais de livraison, taux de rupture, performance fournisseurs, prévision de la demande, et **suivi quasi temps réel** via un pipeline de streaming.

**Stack :** SQL (SQL Server / PostgreSQL) · Power BI (DAX, Power Query) · Excel/VBA · Python · Apache Kafka · Docker

## Architecture (couche streaming)

```
Générateur Python ──► Kafka (topic supply.events) ──► Consommateur Python ──► PostgreSQL (schéma live) ──► Power BI (DirectQuery)
                                  │                                │
                                  └──► supply.events.dlq ◄─────────┘   (messages invalides)
```

Deux familles de KPI :
- **Temps réel** (fenêtres glissantes) : commandes en retard, alertes de rupture, santé du pipeline.
- **Batch** (historique) : OTIF fournisseurs, prévision de la demande, analyses de fond.

## Prérequis

- Docker Desktop (sous Windows : avec le backend WSL2) et Docker Compose v2
- Python 3.10+ (pour les étapes suivantes : producteur et consommateur)
- Power BI Desktop (Windows) et le connecteur PostgreSQL (Npgsql, proposé à l'installation au premier usage)

## Démarrage rapide

```bash
cd streaming
cp .env.example .env          # puis modifie le mot de passe dans .env
docker compose up -d
docker compose ps -a
```

Avec `make` (Linux/macOS/WSL) : `make up`.

Résultat attendu : `sc-kafka` et `sc-postgres` en **healthy**, `sc-kafka-ui` en **running**,
`sc-kafka-init` en **exited (0)** (il a créé les topics puis s'est arrêté, c'est normal).

## Services et ports

| Service | Rôle | Accès |
|---|---|---|
| Kafka (KRaft) | Broker de messages | `localhost:29092` (depuis ta machine) · `kafka:9092` (entre conteneurs) |
| Kafka UI | Visualiser topics et messages | http://localhost:8080 |
| PostgreSQL 16 | Stockage des événements et KPI | `localhost:5432` |

## Vérifications

**1. Topics Kafka**
```bash
docker exec sc-kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --list
# attendu : supply.events  et  supply.events.dlq
```

**2. Base PostgreSQL**
```bash
docker exec sc-postgres sh -c 'psql -U $POSTGRES_USER -d $POSTGRES_DB -c "\dt live.*" -c "\dv live.*"'
# attendu : 4 tables (dim_warehouse, dim_product, fact_events, dead_letter) et 3 vues
```

**3. Test de bout en bout Kafka** (deux terminaux)
```bash
# Terminal 1 : écouter
docker exec -it sc-kafka /opt/kafka/bin/kafka-console-consumer.sh \
  --bootstrap-server localhost:9092 --topic supply.events --from-beginning

# Terminal 2 : envoyer un message (tape une ligne, Entrée, puis Ctrl+C)
docker exec -it sc-kafka /opt/kafka/bin/kafka-console-producer.sh \
  --bootstrap-server localhost:9092 --topic supply.events
```
Le message doit apparaître dans le terminal 1 et dans Kafka UI (Topics > supply.events > Messages).

## Connexion Power BI

Obtenir les données > PostgreSQL :
- Serveur : `localhost:5432` (ou le port défini dans `.env`)
- Base : `supply_chain`
- Mode : **DirectQuery** pour le temps réel
- Objets à charger : `live.vw_kpi_15min`, `live.vw_stock_alerts`, `live.vw_pipeline_health`

## Commandes utiles

| Action | Commande |
|---|---|
| Arrêter (données conservées) | `docker compose down` |
| Logs | `docker compose logs -f --tail=50` |
| Tout réinitialiser (**supprime les données**) | `docker compose down -v` |

> Les scripts de `streaming/sql/` ne s'exécutent qu'à la **première** création de la base.
> Si tu modifies le schéma, fais `docker compose down -v` puis `docker compose up -d`.

## Dépannage

| Problème | Solution |
|---|---|
| `port is already allocated` | Change `POSTGRES_PORT`, `KAFKA_EXTERNAL_PORT` ou `KAFKA_UI_PORT` dans `.env` |
| `sc-kafka` reste `unhealthy` | `docker compose logs kafka` ; vérifie qu'au moins 2 Go de RAM sont alloués à Docker |
| Kafka UI inaccessible | Attends que Kafka soit healthy (≈ 30 s), puis recharge la page |
| Erreur d'authentification PostgreSQL après changement de mot de passe | Le mot de passe est fixé à la 1re création : `docker compose down -v` puis relance |

## Structure du dépôt

```
├── streaming/
│   ├── docker-compose.yml     # Kafka + PostgreSQL + Kafka UI
│   ├── .env.example
│   ├── Makefile
│   ├── sql/01_init_live.sql   # schéma live : dimensions, faits, vues KPI
│   ├── producer/              # (étape 2) générateur d'événements
│   └── consumer/              # (étape 3) Kafka -> PostgreSQL
├── sql/                       # (batch) tables, nettoyage, vues KPI
├── excel/                     # prévision de la demande + macro VBA
├── powerbi/                   # fichier .pbix et captures
├── scripts/                   # génération des données synthétiques
├── data/                      # raw/ et generated/ (ignorés par git)
└── docs/                      # modèle de données, définitions KPI
```

## Avancement

- [x] Étape 1 : infrastructure Docker (Kafka, PostgreSQL, Kafka UI), schéma `live`
- [ ] Étape 2 : producteur d'événements simulés
- [ ] Étape 3 : consommateur Kafka vers PostgreSQL (idempotence, dead letter)
- [ ] Étape 4 : dashboard Power BI temps réel + alertes
- [ ] Étape 5 : partie batch (OTIF fournisseurs, prévision Excel, macro VBA)
