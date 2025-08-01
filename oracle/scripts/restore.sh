#!/bin/bash

# Oracle 복원 스크립트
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
    echo -e "${GREEN}Oracle 복원 도구${NC}"
    echo ""
    echo "사용법: $0 [백업 디렉토리명|백업 파일 경로]"
    echo ""
    echo -e "${BLUE}옵션:${NC}"
    echo "  list                백업 목록 보기"
    echo "  [백업 디렉토리명]     특정 백업에서 복원"
    echo "  [백업 파일 경로]      외부 백업 파일에서 복원"
    echo "  -h|--help           이 도움말 표시"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0 list                              # 백업 목록 보기"
    echo "  $0 20240101_120000_devuser           # 특정 백업 복원"
    echo "  $0 /path/to/backup.dmp               # 외부 파일 복원"
}

# 백업 목록 표시
show_backup_list() {
    echo -e "${GREEN}사용 가능한 백업:${NC}"
    echo ""
    if [ -d "${BACKUP_DIR}" ]; then
        for dir in ${BACKUP_DIR}/*/; do
            if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ] && [ -f "${dir}backup.dmp" ]; then
                dirname=$(basename "$dir")
                # 백업 정보 읽기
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
    "")
        echo -e "${RED}오류: 백업 디렉토리명 또는 파일 경로를 지정하세요.${NC}"
        echo ""
        show_usage
        exit 1
        ;;
    *)
        BACKUP_SOURCE=$1
        ;;
esac

# 백업 소스 확인
if [ -f "$BACKUP_SOURCE" ]; then
    # 외부 파일인 경우
    EXTERNAL_FILE=true
    BACKUP_FILE="$BACKUP_SOURCE"
    BACKUP_INFO=""
    echo -e "${BLUE}외부 백업 파일에서 복원: $BACKUP_FILE${NC}"
elif [ -d "${BACKUP_DIR}/$BACKUP_SOURCE" ]; then
    # 내부 백업 디렉토리인 경우
    EXTERNAL_FILE=false
    BACKUP_PATH="${BACKUP_DIR}/$BACKUP_SOURCE"
    BACKUP_FILE="${BACKUP_PATH}/backup.dmp"
    BACKUP_INFO="${BACKUP_PATH}/backup_info.json"
    
    if [ ! -f "$BACKUP_FILE" ]; then
        echo -e "${RED}오류: 백업 파일이 없습니다: $BACKUP_FILE${NC}"
        exit 1
    fi
    
    echo -e "${BLUE}백업에서 복원: $BACKUP_SOURCE${NC}"
else
    echo -e "${RED}오류: 백업을 찾을 수 없습니다: $BACKUP_SOURCE${NC}"
    echo ""
    show_backup_list
    exit 1
fi

# 백업 정보 표시
if [ -n "$BACKUP_INFO" ] && [ -f "$BACKUP_INFO" ]; then
    echo ""
    echo -e "${YELLOW}백업 정보:${NC}"
    SCHEMA=$(grep '"schema"' "$BACKUP_INFO" | cut -d'"' -f4)
    TYPE=$(grep '"backup_type"' "$BACKUP_INFO" | cut -d'"' -f4)
    DATE=$(grep '"backup_date"' "$BACKUP_INFO" | cut -d'"' -f4)
    echo "  스키마: $SCHEMA"
    echo "  타입: $TYPE"
    echo "  날짜: $DATE"
    echo ""
fi

# 사용자 확인
echo -e "${YELLOW}주의: 복원 시 기존 데이터가 덮어쓰기 될 수 있습니다!${NC}"
echo -n "계속하시겠습니까? (y/N): "
read -r confirm
if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
    echo "복원이 취소되었습니다."
    exit 0
fi

# 타임스탬프 생성 (로그용)
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# Data Pump 디렉토리 설정
echo ""
echo -e "${YELLOW}Data Pump 디렉토리 설정 중...${NC}"
docker exec ${CONTAINER_NAME} bash -c "
    sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba <<EOF
    CREATE OR REPLACE DIRECTORY BACKUP_DIR AS '/dump';
    GRANT READ, WRITE ON DIRECTORY BACKUP_DIR TO PUBLIC;
    EXIT;
EOF
" > /dev/null 2>&1

# 외부 파일인 경우 컨테이너로 복사
if [ "$EXTERNAL_FILE" = true ]; then
    echo -e "${YELLOW}백업 파일을 컨테이너로 복사 중...${NC}"
    RESTORE_DIR="/dump/restore_${TIMESTAMP}"
    docker exec ${CONTAINER_NAME} mkdir -p "$RESTORE_DIR"
    docker cp "$BACKUP_FILE" "${CONTAINER_NAME}:${RESTORE_DIR}/backup.dmp"
    CONTAINER_BACKUP_FILE="${RESTORE_DIR}/backup.dmp"
else
    # 내부 백업인 경우 경로 확인
    CONTAINER_BACKUP_FILE="/dump/$(basename $(dirname $BACKUP_FILE))/backup.dmp"
fi

# 복원 옵션 결정
if [ "$TYPE" = "full" ]; then
    echo ""
    echo -e "${YELLOW}전체 데이터베이스 복원 중...${NC}"
    IMPDP_OPTIONS="full=Y"
else
    # 스키마 복원
    if [ -n "$SCHEMA" ]; then
        echo ""
        echo -e "${YELLOW}스키마 복원 중: $SCHEMA${NC}"
        
        # 스키마가 이미 존재하는지 확인
        SCHEMA_EXISTS=$(docker exec ${CONTAINER_NAME} bash -c "
            echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${SCHEMA}');\" | \
            sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba | \
            grep -i \"^${SCHEMA}\" | head -1
        " 2>/dev/null)
        
        if [ -n "$SCHEMA_EXISTS" ]; then
            echo -e "${YELLOW}기존 스키마 객체를 대체합니다...${NC}"
            IMPDP_OPTIONS="schemas=${SCHEMA} table_exists_action=REPLACE"
        else
            echo -e "${YELLOW}새로운 스키마를 생성합니다...${NC}"
            # 스키마 사용자 생성
            docker exec ${CONTAINER_NAME} bash -c "
                sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba <<EOF
                CREATE USER ${SCHEMA} IDENTIFIED BY ${APP_PASSWORD}
                DEFAULT TABLESPACE USERS
                TEMPORARY TABLESPACE TEMP
                QUOTA UNLIMITED ON USERS;
                
                GRANT CONNECT, RESOURCE TO ${SCHEMA};
                GRANT CREATE VIEW, CREATE PROCEDURE, CREATE SEQUENCE TO ${SCHEMA};
                EXIT;
EOF
            "
            IMPDP_OPTIONS="schemas=${SCHEMA}"
        fi
    else
        # 스키마 정보가 없는 경우 (외부 파일)
        echo ""
        echo -e "${YELLOW}전체 덤프 파일 복원 중...${NC}"
        IMPDP_OPTIONS="full=Y"
    fi
fi

# 복원 실행
echo ""
echo -e "${BLUE}복원 시작...${NC}"

# 로그 파일 경로
if [ "$EXTERNAL_FILE" = true ]; then
    LOG_FILE="${RESTORE_DIR}/restore_${TIMESTAMP}.log"
else
    LOG_FILE="/dump/$(basename $(dirname $BACKUP_FILE))/restore_${TIMESTAMP}.log"
fi

# impdp 실행
docker exec ${CONTAINER_NAME} bash -c "
    impdp system/${SYSTEM_PASSWORD}@localhost:1521/XE \
        directory=BACKUP_DIR \
        dumpfile=$(basename $CONTAINER_BACKUP_FILE) \
        logfile=restore_${TIMESTAMP}.log \
        ${IMPDP_OPTIONS}
"

# 복원 결과 확인
if [ $? -eq 0 ]; then
    echo ""
    echo -e "${GREEN}✓ 복원이 완료되었습니다!${NC}"
    echo "로그 파일: ${LOG_FILE}"
    
    # 외부 파일 정리
    if [ "$EXTERNAL_FILE" = true ]; then
        echo ""
        echo -e "${YELLOW}임시 파일 정리 중...${NC}"
        docker exec ${CONTAINER_NAME} rm -rf "$RESTORE_DIR"
    fi
    
    # 복원된 객체 확인
    if [ -n "$SCHEMA" ] && [ "$TYPE" != "full" ]; then
        echo ""
        echo -e "${BLUE}복원된 스키마 정보:${NC}"
        docker exec ${CONTAINER_NAME} bash -c "
            echo \"SELECT TABLE_NAME FROM DBA_TABLES WHERE OWNER = UPPER('${SCHEMA}') ORDER BY TABLE_NAME;\" | \
            sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba
        "
    fi
else
    echo ""
    echo -e "${RED}✗ 복원 실패${NC}"
    echo "로그 파일을 확인하세요: ${LOG_FILE}"
    exit 1
fi