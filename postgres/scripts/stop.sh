#!/bin/bash

# PostgreSQL 서비스 중지 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

cd "$SERVICE_DIR"

# 옵션 처리
if [ "$1" = "--down" ]; then
    echo "PostgreSQL 컨테이너 중지 및 제거 중..."
    docker-compose down
else
    echo "PostgreSQL 서비스 중지 중..."
    docker-compose stop
fi

echo "완료"