#!/bin/bash

# Tibero 백업 스크립트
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

# 백업할 사용자 설정
TARGET_USER=${1:-$USER}

# 백업 디렉토리 생성
BACKUP_DIR="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_USER}"
mkdir -p "$BACKUP_DIR"

echo "백업 시작: ${TARGET_USER} 스키마"
echo "백업 위치: $BACKUP_DIR"

# 백업 실행
docker exec ${CONTAINER_NAME} bash -c "
    source /etc/profile.d/tibero.sh
    
    # 스키마 크기 확인
    SCHEMA_SIZE=\$(echo \"
        SELECT ROUND(SUM(bytes)/1024/1024, 2) 
        FROM dba_segments 
        WHERE owner = UPPER('${TARGET_USER}');
    \" | tbsql -s sys/tibero 2>/dev/null | grep -E '^[0-9]' || echo '0')
    
    echo \"스키마 크기: \${SCHEMA_SIZE}MB\"
    
    # tbexport 실행
    cd /opt/tibero/dump
    tbexport userid=sys/tibero owner=${TARGET_USER} file=${TIMESTAMP}_${TARGET_USER}/backup.dat log=${TIMESTAMP}_${TARGET_USER}/backup.log
"

# 백업 정보 저장
cat > "$BACKUP_DIR/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "schema": "${TARGET_USER}",
    "container": "${CONTAINER_NAME}",
    "date": "$(date)",
    "file": "backup.dat",
    "log": "backup.log"
}
EOF

# 백업 파일 크기 확인
if [ -f "$BACKUP_DIR/backup.dat" ]; then
    BACKUP_SIZE=$(ls -lh "$BACKUP_DIR/backup.dat" | awk '{print $5}')
    echo "백업 완료! 파일 크기: $BACKUP_SIZE"
else
    echo "경고: 백업 파일이 생성되지 않았습니다."
fi

# 오래된 백업 정리 (30일 이상)
echo "오래된 백업 정리 중..."
find "$SERVICE_DIR/dump" -type d -mtime +30 -exec rm -rf {} + 2>/dev/null || true

echo "백업이 완료되었습니다: $BACKUP_DIR"