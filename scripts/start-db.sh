#!/bin/bash

# Script to start specific database services
# Usage: ./start-db.sh [service1] [service2] ...
# Example: ./start-db.sh mariadb redis

if [ $# -eq 0 ]; then
    echo "Usage: $0 [service1] [service2] ..."
    echo "Available services: mariadb, postgres, redis, tibero"
    echo "Example: $0 mariadb redis"
    exit 1
fi

COMPOSE_FILES="-f docker-compose.yml"

for service in "$@"; do
    case $service in
        mariadb)
            COMPOSE_FILES="$COMPOSE_FILES -f mariadb/docker-compose.mariadb.yml"
            ;;
        postgres)
            COMPOSE_FILES="$COMPOSE_FILES -f postgres/docker-compose.postgres.yml"
            ;;
        redis)
            COMPOSE_FILES="$COMPOSE_FILES -f redis/docker-compose.redis.yml"
            ;;
        tibero)
            COMPOSE_FILES="$COMPOSE_FILES -f tibero/docker-compose.tibero.yml"
            ;;
        *)
            echo "Unknown service: $service"
            echo "Available services: mariadb, postgres, redis, tibero"
            exit 1
            ;;
    esac
done

echo "Starting selected services: $@"
docker-compose $COMPOSE_FILES up -d

echo "Services started. Use 'docker-compose ps' to check status."