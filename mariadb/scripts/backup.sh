#!/bin/bash

# MariaDB 백업 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo -e "${RED}오류: .env 파일을 찾을 수 없습니다.${NC}"
    exit 1
fi

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
    echo "먼저 서비스를 시작하세요: ./scripts/start.sh"
    exit 1
fi

# 사용법 표시
show_usage() {
    echo -e "${GREEN}MariaDB 백업 도구${NC}"
    echo ""
    echo "사용법: $0 [옵션] [데이터베이스명]"
    echo ""
    echo -e "${BLUE}옵션:${NC}"
    echo "  list           백업 목록 보기"
    echo "  all            모든 데이터베이스 백업"
    echo "  [데이터베이스명]  특정 데이터베이스 백업"
    echo "  -h|--help      이 도움말 표시"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0              # 기본 데이터베이스(${DATABASE}) 백업"
    echo "  $0 list         # 백업 목록 보기"
    echo "  $0 all          # 모든 데이터베이스 백업"
    echo "  $0 mydb         # mydb 데이터베이스 백업"
}

# 백업 목록 표시
show_backup_list() {
    echo -e "${GREEN}백업 목록:${NC}"
    echo ""
    if [ -d "${BACKUP_DIR}" ]; then
        for dir in ${BACKUP_DIR}/*/; do
            if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ]; then
                dirname=$(basename "$dir")
                # 백업 정보 읽기
                if [ -f "${dir}backup.sql.gz" ]; then
                    FILE_SIZE=$(ls -lh "${dir}backup.sql.gz" | awk '{print $5}')
                    DATABASE=$(grep '"database"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                    
                    echo "  $dirname"
                    echo "    데이터베이스: $DATABASE"
                    echo "    날짜: $DATE"
                    echo "    크기: $FILE_SIZE"
                    echo ""
                fi
            fi
        done 2>/dev/null || echo "백업이 없습니다."
    else
        echo "백업 디렉토리가 없습니다."
    fi
}

# 첫 번째 인자 처리
case "$1" in
    --help|-h)
        show_usage
        exit 0
        ;;
    list)
        show_backup_list
        exit 0
        ;;
    all)
        BACKUP_MODE="all"
        TARGET_DB="all_databases"
        ;;
    "")
        BACKUP_MODE="single"
        TARGET_DB=${DATABASE}
        ;;
    *)
        BACKUP_MODE="single"
        TARGET_DB=$1
        
        # 데이터베이스 존재 확인
        DB_EXISTS=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SHOW DATABASES LIKE '${TARGET_DB}';" -s 2>/dev/null)
        if [ -z "$DB_EXISTS" ]; then
            echo -e "${RED}오류: 데이터베이스 '${TARGET_DB}'가 존재하지 않습니다.${NC}"
            exit 1
        fi
        ;;
esac

# 타임스탬프 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# 백업 디렉토리 생성
BACKUP_PATH="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_DB}"
mkdir -p "$BACKUP_PATH"

echo -e "${BLUE}백업 시작: ${TARGET_DB}${NC}"
echo "백업 위치: $BACKUP_PATH"
echo ""

# MariaDB 버전 확인
MARIADB_VERSION=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SELECT VERSION();" -s 2>/dev/null | tail -1)

# 백업 실행
if [ "$BACKUP_MODE" = "all" ]; then
    echo -e "${YELLOW}모든 데이터베이스 백업 중...${NC}"
    
    # 전체 DB 크기 확인 (에러 처리 포함)
    DB_SIZE=$(docker exec ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${ROOT_PASSWORD}' -e \"SELECT COALESCE(ROUND(SUM(data_length + index_length) / 1024 / 1024, 2), 0) FROM information_schema.tables;\" -s 2>/dev/null" | tail -1)
    DB_SIZE=${DB_SIZE:-100}  # 기본값 설정
    if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE=100  # 숫자가 아닌 경우 기본값
    fi
    echo "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
    
    # 모든 데이터베이스 백업 (진행률 표시)
    docker exec ${CONTAINER_NAME} bash -c "
        mariadb-dump -uroot -p'${ROOT_PASSWORD}' \
            --all-databases \
            --single-transaction \
            --extended-insert=FALSE \
            --default-character-set=${CHARSET} \
            --set-charset \
            --complete-insert \
            --routines \
            --triggers \
            --events \
            | \
            pv -N 'Dumping' | \
            gzip
    " > "$BACKUP_PATH/backup.sql.gz"
else
    echo -e "${YELLOW}데이터베이스 백업 중: ${TARGET_DB}${NC}"
    
    # 특정 DB 크기 확인 (에러 처리 포함)
    DB_SIZE=$(docker exec ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${ROOT_PASSWORD}' -e \"SELECT COALESCE(ROUND(SUM(data_length + index_length) / 1024 / 1024, 2), 0) FROM information_schema.tables WHERE table_schema = '${TARGET_DB}';\" -s 2>/dev/null" | tail -1)
    DB_SIZE=${DB_SIZE:-50}  # 기본값 설정
    if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE=50  # 숫자가 아닌 경우 기본값
    fi
    echo "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
    
    # 특정 데이터베이스 백업 (진행률 표시)
    docker exec ${CONTAINER_NAME} bash -c "
        mariadb-dump -uroot -p'${ROOT_PASSWORD}' \
            ${TARGET_DB} \
            --single-transaction \
            --extended-insert=FALSE \
            --default-character-set=${CHARSET} \
            --set-charset \
            --complete-insert \
            --routines \
            --triggers \
            --events \
            | \
            pv -N 'Dumping' | \
            gzip
    " > "$BACKUP_PATH/backup.sql.gz"
fi

# 백업 성공 여부 확인
if [ $? -eq 0 ] && [ -f "$BACKUP_PATH/backup.sql.gz" ]; then
    # 백업 파일 크기 확인
    BACKUP_SIZE=$(ls -lh "$BACKUP_PATH/backup.sql.gz" | awk '{print $5}')
    
    # 백업 정보 저장
    cat > "$BACKUP_PATH/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "database": "${TARGET_DB}",
    "backup_type": "${BACKUP_MODE}",
    "container": "${CONTAINER_NAME}",
    "mariadb_version": "${MARIADB_VERSION}",
    "backup_date": "$(date -Iseconds)",
    "file": "backup.sql.gz",
    "backup_size": "${BACKUP_SIZE}",
    "charset": "${CHARSET}",
    "collation": "${COLLATION}"
}
EOF
    
    echo ""
    echo -e "${GREEN}✓ 백업이 완료되었습니다!${NC}"
    echo "백업 크기: $BACKUP_SIZE"
    
    # 오래된 백업 정리 (30일 이상)
    echo ""
    echo "오래된 백업 정리 중..."
    find "${BACKUP_DIR}" -type d -mtime +30 -exec rm -rf {} + 2>/dev/null || true
    
    echo ""
    echo -e "${BLUE}백업 위치: $BACKUP_PATH${NC}"
else
    echo ""
    echo -e "${RED}✗ 백업 실패${NC}"
    # 실패한 디렉토리 정리
    rm -rf "$BACKUP_PATH"
    exit 1
fi