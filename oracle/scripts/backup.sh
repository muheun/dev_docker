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
        SCHEMA_EXISTS=$(docker exec ${CONTAINER_NAME} su - oracle -c "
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
    sqlplus -s sys/oracle@localhost:1521/XE as sysdba | \
    grep 'Oracle' | head -1
" 2>/dev/null)

# 크기 측정 및 예상 시간 계산
echo -e "${YELLOW}백업 준비 중...${NC}"

if [ "$BACKUP_MODE" = "full" ]; then
    # 전체 데이터베이스 크기 측정
    DB_SIZE_MB=$(docker exec ${CONTAINER_NAME} bash -c "
        echo 'SELECT ROUND(SUM(BYTES)/(1024*1024), 2) FROM DBA_DATA_FILES;' | \
        sqlplus -s sys/oracle@localhost:1521/XE as sysdba | \
        grep -E '^[0-9]+' | head -1
    " 2>/dev/null)
    DB_SIZE_MB=${DB_SIZE_MB:-100}  # 기본값 설정
    if [[ ! "$DB_SIZE_MB" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE_MB=100
    fi
    echo "데이터베이스 크기: 약 ${DB_SIZE_MB}MB (압축 전)"
else
    # 스키마 크기 측정
    SCHEMA_SIZE_MB=$(docker exec ${CONTAINER_NAME} bash -c "
        echo \"SELECT ROUND(SUM(BYTES)/(1024*1024), 2) FROM DBA_SEGMENTS WHERE OWNER = UPPER('${TARGET_SCHEMA}');\" | \
        sqlplus -s sys/oracle@localhost:1521/XE as sysdba | \
        grep -E '^[0-9]+' | head -1
    " 2>/dev/null)
    SCHEMA_SIZE_MB=${SCHEMA_SIZE_MB:-50}  # 기본값 설정
    if [[ ! "$SCHEMA_SIZE_MB" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        SCHEMA_SIZE_MB=50
    fi
    echo "스키마 크기: 약 ${SCHEMA_SIZE_MB}MB (압축 전)"
fi

# 백업 실행 (Oracle 11g는 exp 사용)
echo ""
if [ "$BACKUP_MODE" = "full" ]; then
    echo -e "${YELLOW}전체 데이터베이스 백업 중...${NC}"
    
    # 전체 백업 (exp 사용)
    docker exec ${CONTAINER_NAME} bash -l -c "exp system/oracle@localhost:1521/XE \
        full=Y \
        file=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.dmp \
        log=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.log \
        compress=Y \
        consistent=Y \
        statistics=NONE"
else
    echo -e "${YELLOW}스키마 백업 중: ${TARGET_SCHEMA}${NC}"
    
    # 스키마 백업 (exp 사용)
    docker exec ${CONTAINER_NAME} bash -l -c "exp system/oracle@localhost:1521/XE \
        owner=${TARGET_SCHEMA} \
        file=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.dmp \
        log=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.log \
        compress=Y \
        consistent=Y \
        statistics=NONE"
fi

# 백업 성공 여부 확인 (덤프 파일과 로그 내용 모두 검사)
BACKUP_SUCCESS=false
if [ -f "$BACKUP_PATH/backup.dmp" ] && [ -s "$BACKUP_PATH/backup.dmp" ]; then
    # 로그 파일에서 exp 성공 확인
    if [ -f "$BACKUP_PATH/backup.log" ] && grep -q "Export terminated successfully" "$BACKUP_PATH/backup.log"; then
        BACKUP_SUCCESS=true
    fi
fi

if [ "$BACKUP_SUCCESS" = true ]; then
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
    "characterset": "${ORACLE_CHARACTERSET}",
    "exp_compress": "Y"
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
    
    # 상세한 에러 정보 표시
    if [ -f "$BACKUP_PATH/backup.log" ]; then
        echo "로그 파일 내용 (마지막 10줄):"
        tail -10 "$BACKUP_PATH/backup.log" | sed 's/^/  /'
    fi
    
    echo "로그 파일: $BACKUP_PATH/backup.log"
    
    # 로그 파일에서 ORA- 오류 찾기
    if [ -f "$BACKUP_PATH/backup.log" ]; then
        echo ""
        echo "주요 오류:"
        grep -i "ORA-" "$BACKUP_PATH/backup.log" | head -5 | sed 's/^/  /' || echo "  오류 내용을 찾을 수 없습니다."
    fi
    
    # 실패한 디렉토리는 디버깅을 위해 유지
    echo -e "${YELLOW}디버깅을 위해 실패한 백업 디렉토리를 유지합니다.${NC}"
    exit 1
fi