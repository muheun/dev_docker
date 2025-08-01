#!/bin/bash

# Oracle 백업 스크립트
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
    echo -e "${GREEN}Oracle 백업 도구${NC}"
    echo ""
    echo "사용법: $0 [옵션] [스키마명]"
    echo ""
    echo -e "${BLUE}옵션:${NC}"
    echo "  list           백업 목록 보기"
    echo "  full           전체 데이터베이스 백업 (DBA 권한 필요)"
    echo "  [스키마명]      특정 스키마 백업"
    echo "  -h|--help      이 도움말 표시"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0              # 기본 스키마(${APP_USER}) 백업"
    echo "  $0 list         # 백업 목록 보기"
    echo "  $0 full         # 전체 데이터베이스 백업"
    echo "  $0 hr           # HR 스키마 백업"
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
                if [ -f "${dir}backup.dmp" ]; then
                    FILE_SIZE=$(ls -lh "${dir}backup.dmp" | awk '{print $5}')
                    SCHEMA=$(grep '"schema"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                    TYPE=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4)
                    
                    echo "  $dirname"
                    echo "    타입: $TYPE"
                    echo "    스키마: $SCHEMA"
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
    full)
        BACKUP_MODE="full"
        TARGET_SCHEMA="FULL_DATABASE"
        ;;
    "")
        BACKUP_MODE="schema"
        TARGET_SCHEMA=${APP_USER}
        ;;
    *)
        BACKUP_MODE="schema"
        TARGET_SCHEMA=$1
        
        # 스키마 존재 확인
        SCHEMA_EXISTS=$(docker exec ${CONTAINER_NAME} bash -c "
            echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${TARGET_SCHEMA}');\" | \
            sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba | \
            grep -i \"^${TARGET_SCHEMA}\" | head -1
        " 2>/dev/null)
        
        if [ -z "$SCHEMA_EXISTS" ]; then
            echo -e "${RED}오류: 스키마 '${TARGET_SCHEMA}'가 존재하지 않습니다.${NC}"
            exit 1
        fi
        ;;
esac

# 타임스탬프 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# 백업 디렉토리 생성
BACKUP_PATH="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_SCHEMA}"
mkdir -p "$BACKUP_PATH"

echo -e "${BLUE}백업 시작: ${TARGET_SCHEMA}${NC}"
echo "백업 위치: $BACKUP_PATH"
echo ""

# Oracle 버전 확인
ORACLE_VERSION=$(docker exec ${CONTAINER_NAME} bash -c "
    echo 'SELECT BANNER FROM V\$VERSION WHERE ROWNUM = 1;' | \
    sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba | \
    grep 'Oracle' | head -1
" 2>/dev/null)

# Data Pump 디렉토리 생성
echo -e "${YELLOW}Data Pump 디렉토리 설정 중...${NC}"
docker exec ${CONTAINER_NAME} bash -c "
    sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba <<EOF
    CREATE OR REPLACE DIRECTORY BACKUP_DIR AS '/dump';
    GRANT READ, WRITE ON DIRECTORY BACKUP_DIR TO PUBLIC;
    EXIT;
EOF
" > /dev/null 2>&1

# 백업 실행
if [ "$BACKUP_MODE" = "full" ]; then
    echo -e "${YELLOW}전체 데이터베이스 백업 중...${NC}"
    
    # 전체 백업 (expdp 사용)
    docker exec ${CONTAINER_NAME} bash -c "
        cd /dump
        expdp system/${SYSTEM_PASSWORD}@localhost:1521/XE \
            full=Y \
            directory=BACKUP_DIR \
            dumpfile=backup.dmp \
            logfile=backup.log \
            flashback_time=SYSTIMESTAMP
    "
    
    # 파일 이동
    docker exec ${CONTAINER_NAME} bash -c "
        mv /dump/backup.dmp /dump/${TIMESTAMP}_${TARGET_SCHEMA}/
        mv /dump/backup.log /dump/${TIMESTAMP}_${TARGET_SCHEMA}/
    " 2>/dev/null
else
    echo -e "${YELLOW}스키마 백업 중: ${TARGET_SCHEMA}${NC}"
    
    # 스키마 백업 (expdp 사용)
    docker exec ${CONTAINER_NAME} bash -c "
        cd /dump
        expdp system/${SYSTEM_PASSWORD}@localhost:1521/XE \
            schemas=${TARGET_SCHEMA} \
            directory=BACKUP_DIR \
            dumpfile=backup.dmp \
            logfile=backup.log \
            flashback_time=SYSTIMESTAMP
    "
    
    # 파일 이동
    docker exec ${CONTAINER_NAME} bash -c "
        mv /dump/backup.dmp /dump/${TIMESTAMP}_${TARGET_SCHEMA}/
        mv /dump/backup.log /dump/${TIMESTAMP}_${TARGET_SCHEMA}/
    " 2>/dev/null
fi

# 백업 성공 여부 확인
if [ -f "$BACKUP_PATH/backup.dmp" ]; then
    # 백업 파일 크기 확인
    BACKUP_SIZE=$(ls -lh "$BACKUP_PATH/backup.dmp" | awk '{print $5}')
    
    # 백업 정보 저장
    cat > "$BACKUP_PATH/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "schema": "${TARGET_SCHEMA}",
    "backup_type": "${BACKUP_MODE}",
    "container": "${CONTAINER_NAME}",
    "oracle_version": "${ORACLE_VERSION}",
    "backup_date": "$(date -Iseconds)",
    "dumpfile": "backup.dmp",
    "logfile": "backup.log",
    "backup_size": "${BACKUP_SIZE}",
    "characterset": "${ORACLE_CHARACTERSET}"
}
EOF
    
    echo ""
    echo -e "${GREEN}✓ 백업이 완료되었습니다!${NC}"
    echo "백업 크기: $BACKUP_SIZE"
    echo "로그 파일: $BACKUP_PATH/backup.log"
    
    # 오래된 백업 정리 (30일 이상)
    echo ""
    echo "오래된 백업 정리 중..."
    find "${BACKUP_DIR}" -type d -mtime +30 -exec rm -rf {} + 2>/dev/null || true
    
    echo ""
    echo -e "${BLUE}백업 위치: $BACKUP_PATH${NC}"
else
    echo ""
    echo -e "${RED}✗ 백업 실패${NC}"
    echo "로그 확인: $BACKUP_PATH/backup.log"
    # 실패한 디렉토리 정리
    rm -rf "$BACKUP_PATH"
    exit 1
fi