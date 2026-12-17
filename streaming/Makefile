# Raccourcis (Linux/macOS/WSL). Sous Windows sans make : utilise les commandes docker compose du README.
.PHONY: setup up down restart ps logs topics psql tables reset

setup:        ## Crée le fichier .env à partir de l'exemple
	@test -f .env || cp .env.example .env && echo ".env prêt (pense à changer le mot de passe)"

up: setup     ## Démarre toute l'infrastructure
	docker compose up -d
	@echo "Kafka UI : http://localhost:8080"

down:         ## Arrête les conteneurs (données conservées)
	docker compose down

restart: down up

ps:           ## État des services
	docker compose ps -a

logs:         ## Logs en continu (Ctrl+C pour quitter)
	docker compose logs -f --tail=50

topics:       ## Liste les topics Kafka
	docker exec sc-kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --list

psql:         ## Ouvre un shell PostgreSQL
	docker exec -it sc-postgres sh -c 'psql -U $$POSTGRES_USER -d $$POSTGRES_DB'

tables:       ## Affiche les objets du schéma live
	docker exec sc-postgres sh -c 'psql -U $$POSTGRES_USER -d $$POSTGRES_DB -c "\dt live.*" -c "\dv live.*"'

reset:        ## DANGER : supprime aussi les données (volume PostgreSQL)
	docker compose down -v
