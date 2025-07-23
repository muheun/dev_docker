#!/bin/bash

# Start all services
echo "Starting all development services..."

docker-compose \
  -f docker-compose.yml \
  -f mariadb/docker-compose.mariadb.yml \
  -f postgres/docker-compose.postgres.yml \
  -f redis/docker-compose.redis.yml \
  -f tibero/docker-compose.tibero.yml \
  up -d

echo "All services started. Use 'docker-compose ps' to check status."