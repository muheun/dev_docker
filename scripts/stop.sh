#!/bin/bash

# Script to stop specific or all database services
# Usage: ./stop.sh [service1] [service2] ...
# Example: ./stop.sh mariadb redis

COMPOSE_FILES="-f docker-compose.yml"
SERVICES=""
DOWN_FLAG=""

# Check for --down flag
for arg in "$@"; do
    if [ "$arg" = "--down" ]; then
        DOWN_FLAG="true"
        break
    fi
done

if [ $# -eq 0 ] || ([ $# -eq 1 ] && [ "$1" = "--down" ]); then
    # No services specified, stop all
    echo "모든 데이터베이스 서비스를 중지합니다..."
    COMPOSE_FILES="$COMPOSE_FILES -f mariadb/docker-compose.mariadb.yml"
    COMPOSE_FILES="$COMPOSE_FILES -f postgres/docker-compose.postgres.yml"
    COMPOSE_FILES="$COMPOSE_FILES -f redis/docker-compose.redis.yml"
    COMPOSE_FILES="$COMPOSE_FILES -f tibero/docker-compose.tibero.yml"
else
    # Process specified services
    for service in "$@"; do
        if [ "$service" = "--down" ]; then
            continue
        fi
        
        case $service in
            mariadb)
                COMPOSE_FILES="$COMPOSE_FILES -f mariadb/docker-compose.mariadb.yml"
                SERVICES="$SERVICES mariadb"
                ;;
            postgres)
                COMPOSE_FILES="$COMPOSE_FILES -f postgres/docker-compose.postgres.yml"
                SERVICES="$SERVICES postgres"
                ;;
            redis)
                COMPOSE_FILES="$COMPOSE_FILES -f redis/docker-compose.redis.yml"
                SERVICES="$SERVICES redis"
                ;;
            tibero)
                COMPOSE_FILES="$COMPOSE_FILES -f tibero/docker-compose.tibero.yml"
                SERVICES="$SERVICES tibero"
                ;;
            *)
                echo "알 수 없는 서비스: $service"
                echo "사용 가능한 서비스: mariadb, postgres, redis, tibero"
                exit 1
                ;;
        esac
    done
    echo "선택한 서비스를 중지합니다:$SERVICES"
fi

# Execute stop or down command
if [ "$DOWN_FLAG" = "true" ]; then
    echo "컨테이너를 중지하고 삭제합니다..."
    docker-compose $COMPOSE_FILES down
else
    echo "컨테이너를 중지합니다 (삭제하지 않음)..."
    docker-compose $COMPOSE_FILES stop $SERVICES
fi

echo ""
echo "완료! 상태 확인: docker-compose ps"