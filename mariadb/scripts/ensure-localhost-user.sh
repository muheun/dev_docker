#!/bin/bash

# MariaDB Docker 이미지가 localhost 사용자를 생성하지 않는 문제 해결
# 이 스크립트는 컨테이너 시작 후 수동으로 실행하거나 cron으로 실행

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
fi

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    exit 0
fi

# MariaDB 준비 상태 확인
if ! docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SELECT 1" &>/dev/null; then
    exit 0
fi

# localhost 사용자 확인 및 생성
docker exec -i ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "
    -- ${USER}@localhost 생성 (없는 경우에만)
    CREATE USER IF NOT EXISTS '${USER}'@'localhost' IDENTIFIED BY '${PASSWORD}';
    
    -- 권한 부여
    GRANT ALL PRIVILEGES ON \`${DATABASE}\`.* TO '${USER}'@'localhost';
    GRANT CREATE ROUTINE, ALTER ROUTINE, EXECUTE ON \`${DATABASE}\`.* TO '${USER}'@'localhost';
    
    -- 권한 적용
    FLUSH PRIVILEGES;
" 2>/dev/null || true