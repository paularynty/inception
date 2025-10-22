# Configuration
PROJECT_NAME := $(shell basename $(PWD) | tr '[:upper:]' '[:lower:]')
ENV_FILE := srcs/.env
SECRETS_DIR := secrets

# Use conditional shell expansions that won't fail if files don't exist yet
DOMAIN		= $(shell [ -f $(ENV_FILE) ] && grep '^DOMAIN_NAME=' $(ENV_FILE) | cut -d '=' -f2)
ADMIN_USER	= $(shell [ -f $(ENV_FILE) ] && grep '^WORDPRESS_ADMIN_USER=' $(ENV_FILE) | cut -d '=' -f2)
PASS		= $(shell [ -f $(SECRETS_DIR)/wordpress_admin_password.txt ] && cat $(SECRETS_DIR)/wordpress_admin_password.txt)

# Modern Docker Compose (works with both plugin and legacy binary)
DC := docker compose -f srcs/docker-compose.yml --project-name $(PROJECT_NAME)

# Default rule
all: setup fix-permissions
	@echo -e "\x1b[0;33mStarting Inception services...\x1b[0m"
	@$(DC) up -d --build
	@echo -e "\x1b[1;32mInception ready!\x1b[0m\n"
	@echo -e "\x1b[0;35mHow to access WordPress:\x1b[0m"
	@echo "Website URL.........: https://$(DOMAIN)"
	@echo "WordPress admin.....: https://$(DOMAIN)/wp-admin"
	@echo "Admin username......: $(ADMIN_USER)"
	@echo "Admin password......: $(PASS)" 

# ---------------------------
# Program lifecycle commands
# ---------------------------

build: setup fix-permissions
	@echo -e "\x1b[0;33mBuilding images...\x1b[0m"
	@$(DC) build

up: setup fix-permissions
	@echo -e "\x1b[0;33mStarting Inception services...\x1b[0m"
	@$(DC) up -d

down:
	@echo -e "\x1b[0;33mStopping Inception services...\x1b[0m"
	@if [ -f $(ENV_FILE) ]; then \
		$(DC) down; \
	else \
		echo -e "\x1b[0;35m.env not found. Skipping docker-compose down...\x1b[0m"; \
	fi

clean:
	@echo -e "\x1b[0;36mRemoving containers, pruning images and networks...\x1b[0m"
	@if [ -f $(ENV_FILE) ]; then \
		$(DC) down -v --remove-orphans; \
	else \
		echo -e "\x1b[0;35m.env not found. Skipping docker-compose down...\x1b[0m"; \
	fi
	@docker volume prune -f
	@docker image prune -f
	@docker network prune -f

fclean: clean
	@echo -e "\x1b[0;36mDeep cleaning, deleting all data and configurations...\x1b[0m"
	-@sudo rm -rf /home/prynty/data/mariadb/*
	-@sudo rm -rf /home/prynty/data/mariadb/.[!.]*
	-@sudo rm -rf /home/prynty/data/mariadb/..?*
	-@sudo rm -rf /home/prynty/data/wordpress/*
	-@sudo rm -rf /home/prynty/data/wordpress/.[!.]*
	-@sudo rm -rf /home/prynty/data/wordpress/..?*
	-@sudo rm -rf $(SECRETS_DIR)
	-@sudo rm -f $(ENV_FILE)
	@echo -e "\x1b[0;36mDeep clean success!\x1b[0m"

re: fclean all

status:
	@echo -e "\x1b[0;34mDisplaying container statuses...\x1b[0m"
	@$(DC) ps -a

logs:
	@echo -e "\x1b[0;35mDisplaying tailing logs (Ctrl+C to exit)...\x1b[0m"
	@$(DC) logs -f

# ---------------
# Helper targets
# ---------------

setup:
	@if [ ! -f $(ENV_FILE) ]; then \
		echo -e "\x1b[0;33mRunning first-time setup...\x1b[0m"; \
		sh setup.sh; \
	fi

fix-permissions:
	@sudo mkdir -p /home/prynty/data/mariadb /home/prynty/data/wordpress
	@sudo chmod 755 /home/prynty /home/prynty/data
	@sudo chown -R 999:999 /home/prynty/data/mariadb || true
	@sudo chmod -R 700 /home/prynty/data/mariadb || true
	@sudo chown -R 33:33 /home/prynty/data/wordpress || true
	@sudo chmod -R 755 /home/prynty/data/wordpress || true

access:
	@echo -e "\x1b[0;35mHow to access WordPress:\x1b[0m"
	@echo "Website URL.........: https://$(DOMAIN)"
	@echo "WordPress admin.....: https://$(DOMAIN)/wp-admin"
	@echo "Admin username......: $(ADMIN_USER)"
	@echo "Admin password......: $(PASS)"

help:
	@echo "Available 'make' commands:"
	@echo "  all       Builds and starts all services (default)."
	@echo "  up        Starts services without forcing a build."
	@echo "  down      Stops and removes the containers."
	@echo "  re        Rebuilds the project from scratch."
	@echo "  status    Shows the status of all services."
	@echo "  logs      Tails the logs from all running containers."
	@echo "  clean     Removes containers and networks."
	@echo "  fclean    Removes everything, including data and secrets."
	@echo "  help      Shows this help message."

.PHONY: all build up down clean fclean re status logs setup help fix-permissions
