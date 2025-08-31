.PHONY: dev build migrate seed test logs down clean help

# Default target
.DEFAULT_GOAL := help

# Variables
COMPOSE_FILE := docker-compose.yml
APP_SERVICE := app
DB_SERVICE := postgres

## Development targets

dev: ## Run application in development mode with live reload
	@echo "Starting development environment..."
	docker compose up -d $(DB_SERVICE)
	@echo "Waiting for database to be ready..."
	@until docker compose exec $(DB_SERVICE) pg_isready -U climatedesk -d climatedesk; do sleep 2; done
	@echo "Running migrations..."
	@$(MAKE) migrate
	@echo "Seeding data..."
	@$(MAKE) seed
	@echo "Starting application..."
	bal run src/app.bal

build: ## Build Docker images
	@echo "Building Docker images..."
	docker compose build

up: ## Start all services
	@echo "Starting all services..."
	docker compose up -d --build

down: ## Stop and remove all containers
	@echo "Stopping all services..."
	docker compose down

clean: ## Stop containers and remove volumes
	@echo "Cleaning up containers and volumes..."
	docker compose down -v
	docker system prune -f

## Database targets

migrate: ## Run database migrations
	@echo "Running database migrations..."
	@if docker compose ps $(DB_SERVICE) | grep -q "Up"; then \
		docker compose exec $(DB_SERVICE) psql -U climatedesk -d climatedesk -f /docker-entrypoint-initdb.d/001_init.sql; \
		docker compose exec $(DB_SERVICE) psql -U climatedesk -d climatedesk -f /docker-entrypoint-initdb.d/002_indexes.sql; \
	else \
		echo "Database service is not running. Start with 'make up' first."; \
		exit 1; \
	fi

seed: ## Load seed data
	@echo "Loading seed data..."
	@if docker compose ps $(APP_SERVICE) | grep -q "Up"; then \
		docker compose exec $(APP_SERVICE) bal run -Cdb.seed=true; \
	else \
		echo "Application service is not running. Start with 'make up' first."; \
	fi

reset-db: ## Reset database (WARNING: destroys all data)
	@echo "⚠️  WARNING: This will destroy all data!"
	@read -p "Are you sure? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		docker compose down; \
		docker volume rm climatedesk_postgres_data || true; \
		docker compose up -d $(DB_SERVICE); \
		sleep 10; \
		$(MAKE) migrate; \
		$(MAKE) seed; \
	fi

## Testing targets

test: ## Run all tests
	@echo "Running unit tests..."
	bal test
	@echo "Running integration tests..."
	@$(MAKE) test-integration

test-unit: ## Run unit tests only
	@echo "Running unit tests..."
	bal test src/tests/

test-integration: ## Run integration tests
	@echo "Running integration tests..."
	@if ! docker compose ps $(APP_SERVICE) | grep -q "Up"; then \
		echo "Starting services for integration tests..."; \
		docker compose up -d; \
		sleep 30; \
	fi
	bal test src/tests/integration_dryrun_test.bal

## Monitoring targets

logs: ## Tail application logs
	docker compose logs -f $(APP_SERVICE)

logs-db: ## Tail database logs
	docker compose logs -f $(DB_SERVICE)

status: ## Show service status
	docker compose ps

health: ## Check application health
	@echo "Checking application health..."
	@curl -s http://localhost:8080/healthz | jq . || echo "Health check failed"

## API testing targets

test-api: ## Test API endpoints
	@echo "Testing API endpoints..."
	@echo "Health check:"
	curl -s http://localhost:8080/healthz | jq .
	@echo "\nAreas:"
	curl -s http://localhost:8080/v1/areas | jq .
	@echo "\nAlerts:"
	curl -s http://localhost:8080/v1/alerts | jq .

test-dryrun: ## Trigger dry-run scenarios
	@echo "Triggering cloudburst scenario..."
	curl -X POST http://localhost:8080/v1/dryrun/cloudburst
	@echo "\nTriggering flood scenario..."
	curl -X POST http://localhost:8080/v1/dryrun/riverswell
	@echo "\nTriggering smog scenario..."
	curl -X POST http://localhost:8080/v1/dryrun/smog

## Utility targets

shell: ## Open shell in app container
	docker compose exec $(APP_SERVICE) /bin/bash

db-shell: ## Open PostgreSQL shell
	docker compose exec $(DB_SERVICE) psql -U climatedesk -d climatedesk

backup-db: ## Backup database
	@echo "Creating database backup..."
	@mkdir -p backups
	docker compose exec $(DB_SERVICE) pg_dump -U climatedesk climatedesk > backups/climatedesk_$(shell date +%Y%m%d_%H%M%S).sql
	@echo "Backup created in backups/ directory"

restore-db: ## Restore database from backup (usage: make restore-db BACKUP=filename.sql)
	@if [ -z "$(BACKUP)" ]; then \
		echo "Usage: make restore-db BACKUP=filename.sql"; \
		exit 1; \
	fi
	@echo "Restoring database from $(BACKUP)..."
	docker compose exec -T $(DB_SERVICE) psql -U climatedesk -d climatedesk < backups/$(BACKUP)

format: ## Format Ballerina code
	bal format src/

## Documentation targets

docs: ## Generate API documentation
	@echo "API documentation available at:"
	@echo "  OpenAPI spec: ./openapi/climatedesk.yaml"
	@echo "  README: ./README.md"

help: ## Show this help message
	@echo "ClimateDesk Makefile"
	@echo "==================="
	@echo
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'
	@echo
	@echo "Examples:"
	@echo "  make up          # Start all services"
	@echo "  make dev         # Development mode"
	@echo "  make test-dryrun # Test scenarios"
	@echo "  make logs        # View logs"
