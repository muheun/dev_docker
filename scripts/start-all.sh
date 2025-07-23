#!/bin/bash

# Start all services
echo "Starting all development services..."

# Create necessary directories for all services
echo "Creating data directories..."
mkdir -p data/mariadb mariadb/init
mkdir -p data/postgres postgres/init
mkdir -p data/redis
mkdir -p data/tibero tibero/init tibero/dump

# Check for --build flag
BUILD_FLAG=""
if [ "$1" = "--build" ]; then
    BUILD_FLAG="--build"
    echo "Build flag detected, will rebuild images..."
fi

docker-compose \
  -f docker-compose.yml \
  -f mariadb/docker-compose.mariadb.yml \
  -f postgres/docker-compose.postgres.yml \
  -f redis/docker-compose.redis.yml \
  -f tibero/docker-compose.tibero.yml \
  up -d $BUILD_FLAG

echo "All services started. Use 'docker-compose ps' to check status."