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

# PostgreSQL 버전 확인
PG_VERSION=$(docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${TARGET_DB} -t -c "SELECT version();" | head -1)

# 백업 실행 (진행 상황 표시)
print_info "데이터베이스 백업 중: ${TARGET_DB}"

# 데이터베이스 크기 확인
DB_SIZE=$(docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${TARGET_DB} -t -c "SELECT pg_database_size('${TARGET_DB}') / 1024 / 1024;" | xargs 2>/dev/null)
DB_SIZE=${DB_SIZE:-50}  # 기본값 설정
if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
    DB_SIZE=50  # 숫자가 아닌 경우 기본값
fi
print_info "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"

# pg_dump 실행
docker exec ${CONTAINER_NAME} bash -c "
    pg_dump -U ${USER} -d ${TARGET_DB} \
        --verbose \
        --no-owner \
        --no-acl \
        --clean \
        --if-exists \
        | pv -N 'Dumping' | gzip > /tmp/backup.sql.gz
    
    # 백업 파일을 컨테이너 밖으로 복사
    cp /tmp/backup.sql.gz /var/lib/postgresql/data/backup.sql.gz
"

# 백업 성공 여부 확인
if [ $? -eq 0 ] && [ -f "$SERVICE_DIR/data/backup.sql.gz" ]; then
    # 백업 파일 이동
    mv "$SERVICE_DIR/data/backup.sql.gz" "$BACKUP_PATH/backup.sql.gz"
    
    # 백업 파일 크기 확인
    BACKUP_SIZE=$(ls -lh "$BACKUP_PATH/backup.sql.gz" | awk '{print $5}')
    
    # 백업 정보 저장
    cat > "$BACKUP_PATH/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "database": "${TARGET_DB}",
    "backup_type": "${BACKUP_MODE}",
    "container": "${CONTAINER_NAME}",
    "postgres_version": "${PG_VERSION}",
    "backup_date": "$(date -Iseconds)",
    "file": "backup.sql.gz",
    "backup_size": "${BACKUP_SIZE}",
    "encoding": "${ENCODING}",
    "collation": "${COLLATION}"
}
EOF
    
    print_success "백업이 완료되었습니다!"
    print_info "백업 크기: $BACKUP_SIZE"
    
    # 백업 개수 제한 (최대 7개 유지)
    print_info "백업 정리 중 (최대 7개 유지)..."
    BACKUP_COUNT=$(ls -1d "${BACKUP_DIR}"/*/ 2>/dev/null | wc -l)
    if [ "$BACKUP_COUNT" -gt 7 ]; then
        DELETE_COUNT=$((BACKUP_COUNT - 7))
        print_info "오래된 백업 ${DELETE_COUNT}개를 삭제합니다..."
        ls -1dt "${BACKUP_DIR}"/*/ | tail -n "$DELETE_COUNT" | xargs rm -rf
    fi
    
    print_section "백업 완료"
    print_info "백업 위치: $BACKUP_PATH"
else
    print_error "백업 실패"
    
    # 실패한 디렉토리 정리
    print_warning "실패한 백업 디렉토리를 정리합니다."
    rm -rf "$BACKUP_PATH"
    exit 1
fi