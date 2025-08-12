#!/bin/bash

# PostgreSQL 백업 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo "오류: .env 파일을 찾을 수 없습니다."
    exit 1
fi

# 타임스탬프 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# 백업할 데이터베이스 설정
TARGET_DB=${1:-$DB}

# 백업 디렉토리 생성
BACKUP_DIR="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_DB}"
mkdir -p "$BACKUP_DIR"

echo "백업 시작: ${TARGET_DB}"
echo "백업 위치: $BACKUP_DIR"

# 백업 실행 (진행 상황 표시)
docker exec ${CONTAINER_NAME} bash -c "
    # 데이터베이스 크기 확인
    DB_SIZE=\$(psql -U ${USER} -d ${TARGET_DB} -t -c \"
        SELECT pg_database_size('${TARGET_DB}') / 1024 / 1024;
    \" | xargs)
    
    echo \"데이터베이스 크기: \${DB_SIZE}MB\"
    
    # pg_dump with progress
    pg_dump -U ${USER} -d ${TARGET_DB} \
        --verbose \
        --no-owner \
        --no-acl \
        | pv -s \${DB_SIZE}M | gzip > /tmp/backup.sql.gz
    
    # 백업 파일을 컨테이너 밖으로 복사
    cp /tmp/backup.sql.gz /var/lib/postgresql/data/backup.sql.gz
"

# 백업 파일 이동
mv "$SERVICE_DIR/data/backup.sql.gz" "$BACKUP_DIR/backup.sql.gz"

# 백업 정보 저장
cat > "$BACKUP_DIR/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "database": "${TARGET_DB}",
    "container": "${CONTAINER_NAME}",
    "date": "$(date)",
    "file": "backup.sql.gz",
    "encoding": "${ENCODING}",
    "collation": "${COLLATION}"
}
EOF

# 백업 파일 크기 확인
BACKUP_SIZE=$(ls -lh "$BACKUP_DIR/backup.sql.gz" | awk '{print $5}')
echo "백업 완료! 파일 크기: $BACKUP_SIZE"

# 오래된 백업 정리 (30일 이상)
echo "오래된 백업 정리 중..."
find "$SERVICE_DIR/dump" -type d -mtime +30 -exec rm -rf {} + 2>/dev/null || true

echo "백업이 완료되었습니다: $BACKUP_DIR"