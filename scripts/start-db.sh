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
BUILD_FLAG=""

# Check for --build flag
for arg in "$@"; do
    if [ "$arg" = "--build" ]; then
        BUILD_FLAG="--build"
        break
    fi
done

# Process services
for service in "$@"; do
    if [ "$service" = "--build" ]; then
        continue
    fi
    
    case $service in
        mariadb)
            echo "Creating directories for MariaDB..."
            mkdir -p data/mariadb mariadb/init
            COMPOSE_FILES="$COMPOSE_FILES -f mariadb/docker-compose.mariadb.yml"
            ;;
        postgres)
            echo "Creating directories for PostgreSQL..."
            mkdir -p data/postgres postgres/init
            COMPOSE_FILES="$COMPOSE_FILES -f postgres/docker-compose.postgres.yml"
            ;;
        redis)
            echo "Creating directories for Redis..."
            mkdir -p data/redis
            COMPOSE_FILES="$COMPOSE_FILES -f redis/docker-compose.redis.yml"
            ;;
        tibero)
            echo "Creating directories for Tibero..."
            mkdir -p data/tibero tibero/init tibero/dump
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
docker-compose $COMPOSE_FILES up -d $BUILD_FLAG

echo "Services started. Use 'docker-compose ps' to check status."