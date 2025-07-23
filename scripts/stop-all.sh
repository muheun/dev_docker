#!/bin/bash

# Stop all services
echo "Stopping all development services..."

docker-compose \
  -f docker-compose.yml \
  -f mariadb/docker-compose.mariadb.yml \
  -f postgres/docker-compose.postgres.yml \
  -f redis/docker-compose.redis.yml \
  -f tibero/docker-compose.tibero.yml \
  down

echo "All services stopped."