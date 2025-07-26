#!/bin/bash
# MariaDB CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 컨테이너 이름
CONTAINER_NAME="dev-mariadb"

# 백업 기본 디렉토리 (환경변수로 변경 가능)
BACKUP_BASE_DIR="${MARIADB_BACKUP_DIR:-./mariadb/dump}"

# .env 파일 로드 (존재하는 경우)
ENV_FILE="$(dirname "$0")/../.env"
if [ -f "$ENV_FILE" ]; then
    # .env 파일에서 MARIADB_ 로 시작하는 변수만 로드
    export $(grep -E '^MARIADB_' "$ENV_FILE" | xargs)
fi

# MariaDB 환경변수 설정 (기본값 포함)
MARIADB_ROOT_PASSWORD="${MARIADB_ROOT_PASSWORD:-root123!}"
MARIADB_DATABASE="${MARIADB_DATABASE:-devdb}"
MARIADB_USER="${MARIADB_USER:-devuser}"
MARIADB_PASSWORD="${MARIADB_PASSWORD:-dev123!}"
MARIADB_PORT="${MARIADB_PORT:-13306}"
MARIADB_CHARSET="${MARIADB_CHARSET:-utf8mb4}"
MARIADB_COLLATION="${MARIADB_COLLATION:-utf8mb4_unicode_ci}"

# 도움말 표시
show_help() {
    echo -e "${GREEN}MariaDB CLI 도구${NC}"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    echo "명령어:"
    echo "  shell, sh        - MariaDB 컨테이너에 접속"
    echo "  root             - MariaDB 컨테이너에 root로 접속"
    echo "  sql [user] [db]  - mariadb 클라이언트 실행 (기본: root)"
    echo "  status           - 데이터베이스 상태 확인"
    echo "  logs             - 컨테이너 로그 보기"
    echo "  ps               - MariaDB 프로세스 확인"
    echo "  exec <cmd>       - 임의의 명령어 실행"
    echo ""
    echo -e "${YELLOW}백업/복원 명령어:${NC}"
    echo "  backup           - 데이터베이스 백업 (압축)"
    echo "    backup                     # 기본 데이터베이스 백업"
    echo "    backup <db_name>           # 특정 데이터베이스 백업"
    echo "    backup all                 # 모든 데이터베이스 백업"
    echo "    backup list                # 백업 목록 보기"
    echo "  restore          - 데이터베이스 복원"
    echo "    restore                    # 대화형 복원"
    echo "    restore <backup_folder>    # 특정 백업 복원"
    echo "    restore <file.sql.gz> [db] # 외부 파일 복원"
    echo ""
    echo "  백업 위치: ${BACKUP_BASE_DIR}"
    echo "  환경변수 MARIADB_BACKUP_DIR로 변경 가능"
    echo ""
    echo "예제:"
    echo "  $0 sql                     # root 계정으로 SQL 접속"
    echo "  $0 sql devuser             # 특정 사용자로 SQL 접속"
    echo "  $0 sql devuser devdb       # 특정 사용자로 특정 DB 접속"
    echo "  $0 backup                  # 기본 데이터베이스 백업"
    echo "  $0 backup mydb             # mydb 데이터베이스 백업"
    echo "  $0 restore                 # 대화형 복원"
    echo "  $0 restore backup.sql.gz   # 외부 파일을 기본 DB로 복원"
    echo "  $0 restore dump.sql newdb  # 외부 파일을 새 DB로 복원"
}

# 컨테이너 실행 확인
check_container() {
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
        echo "컨테이너를 먼저 시작하세요:"
        echo "  ./scripts/start-db.sh mariadb"
        exit 1
    fi
}

# 명령어 처리
case "$1" in
    help|--help|-h)
        show_help
        ;;
    
    shell|sh)
        check_container
        echo -e "${BLUE}MariaDB 컨테이너에 접속합니다...${NC}"
        docker exec -it ${CONTAINER_NAME} bash
        ;;
    
    root)
        check_container
        echo -e "${YELLOW}Root 권한으로 컨테이너에 접속합니다...${NC}"
        docker exec -it -u root ${CONTAINER_NAME} bash
        ;;
    
    sql)
        check_container
        USER="${2:-root}"
        DATABASE="${3:-}"
        
        if [ "$USER" = "root" ]; then
            PASSWORD="${MARIADB_ROOT_PASSWORD}"
        elif [ "$USER" = "$MARIADB_USER" ]; then
            PASSWORD="${MARIADB_PASSWORD}"
        else
            echo -e "${YELLOW}사용자 $USER의 패스워드를 입력하세요:${NC}"
            read -s PASSWORD
            echo ""
        fi
        
        if [ -n "$DATABASE" ]; then
            echo -e "${BLUE}mariadb 클라이언트에 접속합니다 (${USER}@${DATABASE})...${NC}"
            docker exec -it ${CONTAINER_NAME} mariadb -u${USER} -p"${PASSWORD}" ${DATABASE}
        else
            echo -e "${BLUE}mariadb 클라이언트에 접속합니다 (${USER})...${NC}"
            docker exec -it ${CONTAINER_NAME} mariadb -u${USER} -p"${PASSWORD}"
        fi
        ;;
    
    status)
        check_container
        echo -e "${GREEN}데이터베이스 상태 확인...${NC}"
        echo ""
        
        # MariaDB 버전 확인
        VERSION=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "SELECT VERSION();" -s 2>/dev/null | tail -1)
        if [ -n "$VERSION" ]; then
            echo -e "${GREEN}✓ MariaDB가 실행 중입니다${NC}"
            echo -e "${BLUE}버전${NC}: $VERSION"
            
            # 연결 수 확인
            CONNECTIONS=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "SHOW STATUS LIKE 'Threads_connected';" -s 2>/dev/null | awk '{print $2}')
            echo -e "${BLUE}현재 연결 수${NC}: $CONNECTIONS"
            
            # 데이터베이스 목록
            echo ""
            echo -e "${BLUE}데이터베이스 목록${NC}:"
            docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "SHOW DATABASES;" 2>/dev/null | grep -v "Database\|information_schema\|performance_schema\|mysql\|sys" | sed 's/^/  /'
            
            # 포트 상태
            if docker exec ${CONTAINER_NAME} netstat -tln 2>/dev/null | grep -q ":3306"; then
                echo ""
                echo -e "${BLUE}포트 상태${NC}: ${GREEN}3306 리스닝${NC}"
            fi
        else
            echo -e "${RED}✗ MariaDB에 연결할 수 없습니다${NC}"
        fi
        ;;
    
    logs)
        shift
        echo -e "${BLUE}컨테이너 로그를 표시합니다...${NC}"
        docker logs "$@" ${CONTAINER_NAME}
        ;;
    
    ps)
        check_container
        echo -e "${GREEN}MariaDB 프로세스 확인...${NC}"
        docker exec ${CONTAINER_NAME} ps aux | grep -E "(mysql|mariadb)" | grep -v grep
        ;;
    
    exec)
        check_container
        shift
        if [ $# -eq 0 ]; then
            echo -e "${RED}오류: 실행할 명령어를 지정하세요${NC}"
            exit 1
        fi
        docker exec -it ${CONTAINER_NAME} "$@"
        ;;
    
    backup|export)
        check_container
        shift
        
        # list 명령어 처리
        if [ "$1" = "list" ]; then
            echo -e "${GREEN}백업 목록:${NC}"
            echo ""
            if [ -d "${BACKUP_BASE_DIR}" ]; then
                for dir in ${BACKUP_BASE_DIR}/*/; do
                    if [ -d "$dir" ]; then
                        dirname=$(basename "$dir")
                        # 백업 정보 파일이 있으면 읽기
                        if [ -f "${dir}backup_info.json" ]; then
                            # 실제 백업 파일 크기 확인
                            if [ -f "${dir}backup.sql.gz" ]; then
                                ACTUAL_SIZE=$(du -h "${dir}backup.sql.gz" | cut -f1)
                                DIR_SIZE=$(du -sh "$dir" | cut -f1)
                                
                                # JSON에서 데이터베이스 이름 읽기
                                DATABASE=$(grep '"database"' "${dir}backup_info.json" | cut -d'"' -f4)
                                DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                                
                                echo "  $dirname"
                                echo "    데이터베이스: $DATABASE"
                                echo "    날짜: $DATE"
                                echo "    백업 파일: $ACTUAL_SIZE (디렉토리 전체: $DIR_SIZE)"
                                echo ""
                            else
                                echo "  $dirname - ${RED}백업 파일 없음!${NC}"
                                echo ""
                            fi
                        fi
                    fi
                done 2>/dev/null || echo "백업이 없습니다."
            else
                echo "백업 디렉토리가 없습니다."
            fi
            exit 0
        fi
        
        # 백업할 데이터베이스 결정
        if [ "$1" = "all" ]; then
            # 모든 데이터베이스 백업
            BACKUP_MODE="all"
            DB_NAME="all_databases"
        elif [ -n "$1" ]; then
            # 특정 데이터베이스 백업
            BACKUP_MODE="single"
            DB_NAME="$1"
        else
            # 기본 데이터베이스 백업
            BACKUP_MODE="single"
            DB_NAME="${MARIADB_DATABASE}"
        fi
        
        # 백업 폴더 생성
        TIMESTAMP=$(date +%Y%m%d_%H%M%S)
        BACKUP_DIR="${BACKUP_BASE_DIR}/${TIMESTAMP}_${DB_NAME}"
        mkdir -p "${BACKUP_DIR}"
        
        echo -e "${BLUE}백업 시작: ${DB_NAME}${NC}"
        echo "백업 위치: ${BACKUP_DIR}"
        echo ""
        
        # 백업 파일명
        BACKUP_FILE="backup.sql.gz"
        BACKUP_PATH="${BACKUP_DIR}/${BACKUP_FILE}"
        
        # mysqldump 실행
        echo -e "${YELLOW}데이터베이스 백업 중...${NC}"
        
        # 백업 크기 추정
        if [ "$BACKUP_MODE" = "all" ]; then
            # 모든 데이터베이스의 크기 확인
            # DB 크기 계산 (에러 처리 포함)
            DB_SIZE=$(docker exec ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${MARIADB_ROOT_PASSWORD}' -e \"SELECT COALESCE(ROUND(SUM(data_length + index_length) / 1024 / 1024, 2), 0) FROM information_schema.tables;\" -s 2>/dev/null" | tail -1)
            DB_SIZE=${DB_SIZE:-100}  # 기본값 설정
            if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
                DB_SIZE=100  # 숫자가 아닌 경우 기본값
            fi
            echo "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
            
            # 모든 데이터베이스 백업 (진행률 표시)
            docker exec ${CONTAINER_NAME} bash -c "
                mariadb-dump -uroot -p'${MARIADB_ROOT_PASSWORD}' \
                --all-databases \
                --single-transaction \
                --extended-insert=FALSE \
                --default-character-set=${MARIADB_CHARSET} \
                --set-charset \
                --complete-insert \
                --routines \
                --triggers | \
                pv -N 'Dumping' | \
                gzip
            " > "${BACKUP_PATH}"
        else
            # 특정 데이터베이스의 크기 확인
            # DB 크기 계산 (에러 처리 포함)
            DB_SIZE=$(docker exec ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${MARIADB_ROOT_PASSWORD}' -e \"SELECT COALESCE(ROUND(SUM(data_length + index_length) / 1024 / 1024, 2), 0) FROM information_schema.tables WHERE table_schema = '${DB_NAME}';\" -s 2>/dev/null" | tail -1)
            DB_SIZE=${DB_SIZE:-50}  # 기본값 설정
            if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
                DB_SIZE=50  # 숫자가 아닌 경우 기본값
            fi
            echo "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
            
            # 특정 데이터베이스 백업 (진행률 표시)
            docker exec ${CONTAINER_NAME} bash -c "
                mariadb-dump -uroot -p'${MARIADB_ROOT_PASSWORD}' \
                ${DB_NAME} \
                --single-transaction \
                --extended-insert=FALSE \
                --default-character-set=${MARIADB_CHARSET} \
                --set-charset \
                --complete-insert \
                --routines \
                --triggers | \
                pv -N 'Dumping' | \
                gzip
            " > "${BACKUP_PATH}"
        fi
        
        if [ $? -eq 0 ]; then
            echo -e "${GREEN}✓ 백업 완료${NC}"
            
            # 백업 정보 파일 생성
            echo ""
            echo -e "${YELLOW}백업 정보 생성 중...${NC}"
            
            # 백업 크기 확인
            BACKUP_SIZE=$(du -h "${BACKUP_PATH}" | cut -f1)
            
            cat > "${BACKUP_DIR}/backup_info.json" << EOF
{
  "backup_date": "$(date -Iseconds)",
  "database": "${DB_NAME}",
  "backup_type": "${BACKUP_MODE}",
  "mariadb_version": "11",
  "backup_dir": "${BACKUP_DIR}",
  "backup_size": "${BACKUP_SIZE}",
  "files": {
    "sql_dump": "${BACKUP_FILE}"
  }
}
EOF
            
            echo ""
            echo -e "${GREEN}✓ 백업이 완료되었습니다!${NC}"
            echo "백업 위치: ${BACKUP_DIR}"
            echo "백업 크기: ${BACKUP_SIZE}"
            echo ""
            echo "백업 내용:"
            ls -la "${BACKUP_DIR}/"
        else
            echo -e "${RED}✗ 백업 실패${NC}"
            # 실패한 디렉토리 정리
            rm -rf "${BACKUP_DIR}"
            exit 1
        fi
        ;;
    
    restore|import)
        check_container
        shift
        
        # 외부 파일 경로가 지정된 경우
        if [ -f "$1" ]; then
            EXTERNAL_FILE="$1"
            shift
            TARGET_DB="${1:-$MARIADB_DATABASE}"
            
            echo -e "${GREEN}외부 백업 파일 복원${NC}"
            echo "파일: ${EXTERNAL_FILE}"
            echo "대상 데이터베이스: ${TARGET_DB}"
            echo ""
            
            # 파일 형식 확인
            if [[ "$EXTERNAL_FILE" == *.gz ]]; then
                RESTORE_CMD="zcat"
            else
                RESTORE_CMD="cat"
            fi
            
            # 데이터베이스 존재 확인
            DB_EXISTS=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "SHOW DATABASES LIKE '${TARGET_DB}';" -s 2>/dev/null)
            if [ -z "$DB_EXISTS" ]; then
                echo -e "${YELLOW}데이터베이스 '${TARGET_DB}'가 존재하지 않습니다. 생성 중...${NC}"
                docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "CREATE DATABASE IF NOT EXISTS \`${TARGET_DB}\` DEFAULT CHARACTER SET ${MARIADB_CHARSET} COLLATE ${MARIADB_COLLATION};"
                echo -e "${GREEN}✓ 데이터베이스 생성됨${NC}"
            fi
            
            # 복원 실행 (DEFINER 제거 및 진행률 표시)
            echo -e "${YELLOW}복원 중... (DEFINER 자동 제거)${NC}"
            FILE_SIZE=$(stat -c%s "${EXTERNAL_FILE}" 2>/dev/null || stat -f%z "${EXTERNAL_FILE}" 2>/dev/null)
            # bc 없이 MB 계산 (awk 사용)
            if [ -n "$FILE_SIZE" ] && [ "$FILE_SIZE" -gt 0 ]; then
                FILE_SIZE_MB=$(awk "BEGIN {printf \"%.2f\", $FILE_SIZE / 1048576}")
            else
                FILE_SIZE_MB="0"
            fi
            echo "파일 크기: ${FILE_SIZE_MB}MB"
            
            # 외부 파일을 컨테이너로 복사
            echo "백업 파일을 컨테이너로 복사 중..."
            TEMP_FILE="/tmp/external_restore_$(date +%s).sql${EXTERNAL_FILE##*.}"
            docker cp "${EXTERNAL_FILE}" ${CONTAINER_NAME}:${TEMP_FILE}
            
            # 컨테이너 내부에서 복원 실행
            echo "복원 진행 중..."
            if [ "$RESTORE_CMD" = "zcat" ]; then
                docker exec ${CONTAINER_NAME} bash -c "
                    pv ${TEMP_FILE} | \
                    zcat | \
                    sed 's/DEFINER=[^*]*\*/\*/g' | \
                    mariadb -uroot -p'${MARIADB_ROOT_PASSWORD}' ${TARGET_DB}
                "
            else
                docker exec ${CONTAINER_NAME} bash -c "
                    pv ${TEMP_FILE} | \
                    sed 's/DEFINER=[^*]*\*/\*/g' | \
                    mariadb -uroot -p'${MARIADB_ROOT_PASSWORD}' ${TARGET_DB}
                "
            fi
            
            # 임시 파일 정리
            docker exec ${CONTAINER_NAME} rm -f ${TEMP_FILE}
            
            if [ $? -eq 0 ]; then
                echo -e "${GREEN}✓ 복원이 완료되었습니다${NC}"
                
                # 테이블 수 확인
                TABLE_COUNT=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${TARGET_DB}';" -s 2>/dev/null)
                echo "복원된 테이블 수: $TABLE_COUNT"
            else
                echo -e "${RED}✗ 복원 중 오류가 발생했습니다${NC}"
                exit 1
            fi
            exit 0
        fi
        
        # 백업 폴더가 지정되지 않은 경우 - 대화형 모드
        if [ -z "$1" ]; then
            echo -e "${GREEN}사용 가능한 백업:${NC}"
            echo ""
            
            if [ ! -d "${BACKUP_BASE_DIR}" ]; then
                echo -e "${RED}백업 디렉토리가 없습니다.${NC}"
                echo "먼저 백업을 수행하세요: $0 backup"
                exit 1
            fi
            
            # 백업 폴더 목록
            BACKUP_DIRS=()
            i=1
            for dir in ${BACKUP_BASE_DIR}/*/; do
                if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ]; then
                    dirname=$(basename "$dir")
                    # backup_info.json에서 정보 읽기
                    DATABASE=$(grep '"database"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4)
                    
                    # 실제 파일 크기 확인
                    if [ -f "${dir}backup.sql.gz" ]; then
                        ACTUAL_SIZE=$(du -h "${dir}backup.sql.gz" | cut -f1)
                        SIZE_INFO="백업 파일: $ACTUAL_SIZE"
                    else
                        SIZE_INFO="${RED}백업 파일 없음!${NC}"
                    fi
                    
                    echo "  $i) $dirname"
                    echo "     데이터베이스: $DATABASE"
                    echo "     $SIZE_INFO"
                    echo "     날짜: $DATE"
                    echo ""
                    
                    BACKUP_DIRS+=("$dirname")
                    i=$((i + 1))
                fi
            done
            
            if [ ${#BACKUP_DIRS[@]} -eq 0 ]; then
                echo -e "${RED}백업이 없습니다.${NC}"
                exit 1
            fi
            
            read -p "복원할 백업 번호를 선택하세요 (취소: 0): " BACKUP_NUM
            
            if [ "$BACKUP_NUM" = "0" ] || [ -z "$BACKUP_NUM" ]; then
                echo "복원이 취소되었습니다."
                exit 0
            fi
            
            if [ "$BACKUP_NUM" -lt 1 ] || [ "$BACKUP_NUM" -gt ${#BACKUP_DIRS[@]} ]; then
                echo -e "${RED}잘못된 선택입니다.${NC}"
                exit 1
            fi
            
            BACKUP_FOLDER="${BACKUP_DIRS[$((BACKUP_NUM-1))]}"
        else
            BACKUP_FOLDER="$1"
        fi
        
        # 백업 폴더 확인
        BACKUP_PATH="${BACKUP_BASE_DIR}/${BACKUP_FOLDER}"
        if [ ! -d "$BACKUP_PATH" ]; then
            echo -e "${RED}오류: 백업 폴더를 찾을 수 없습니다: ${BACKUP_FOLDER}${NC}"
            echo "사용 가능한 백업: $0 backup list"
            exit 1
        fi
        
        # 백업 정보 읽기
        if [ -f "${BACKUP_PATH}/backup_info.json" ]; then
            BACKUP_DB=$(grep '"database"' "${BACKUP_PATH}/backup_info.json" | cut -d'"' -f4)
            BACKUP_TYPE=$(grep '"backup_type"' "${BACKUP_PATH}/backup_info.json" | cut -d'"' -f4)
        fi
        
        echo ""
        echo -e "${BLUE}복원 시작...${NC}"
        echo "백업: ${BACKUP_FOLDER}"
        echo "데이터베이스: ${BACKUP_DB}"
        
        # 복원 대상 데이터베이스 선택
        if [ "$BACKUP_TYPE" = "all" ]; then
            echo -e "${YELLOW}경고: 모든 데이터베이스를 복원합니다!${NC}"
            read -p "계속하시겠습니까? (yes/no): " CONFIRM
            if [ "$CONFIRM" != "yes" ]; then
                echo "복원이 취소되었습니다."
                exit 0
            fi
            TARGET_DB=""
        else
            read -p "복원할 데이터베이스 이름 (기본: ${BACKUP_DB}): " TARGET_DB
            TARGET_DB="${TARGET_DB:-$BACKUP_DB}"
            
            # 데이터베이스 존재 확인
            DB_EXISTS=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "SHOW DATABASES LIKE '${TARGET_DB}';" -s 2>/dev/null)
            if [ -z "$DB_EXISTS" ]; then
                echo -e "${YELLOW}데이터베이스 '${TARGET_DB}'가 존재하지 않습니다. 생성하시겠습니까?${NC}"
                read -p "(yes/no): " CREATE_DB
                if [ "$CREATE_DB" = "yes" ]; then
                    docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "CREATE DATABASE IF NOT EXISTS \`${TARGET_DB}\` DEFAULT CHARACTER SET ${MARIADB_CHARSET} COLLATE ${MARIADB_COLLATION};"
                    echo -e "${GREEN}✓ 데이터베이스 생성됨${NC}"
                else
                    echo "복원이 취소되었습니다."
                    exit 0
                fi
            fi
        fi
        
        # 백업 파일 존재 확인
        if [ ! -f "${BACKUP_PATH}/backup.sql.gz" ]; then
            echo -e "${RED}오류: 백업 파일이 없습니다: ${BACKUP_PATH}/backup.sql.gz${NC}"
            exit 1
        fi
        
        # 백업 파일 크기 확인
        FILE_SIZE=$(stat -c%s "${BACKUP_PATH}/backup.sql.gz" 2>/dev/null || stat -f%z "${BACKUP_PATH}/backup.sql.gz" 2>/dev/null)
        # bc 없이 MB 계산 (awk 사용)
        if [ -n "$FILE_SIZE" ] && [ "$FILE_SIZE" -gt 0 ]; then
            FILE_SIZE_MB=$(awk "BEGIN {printf \"%.2f\", $FILE_SIZE / 1048576}")
        else
            FILE_SIZE_MB="0"
        fi
        
        if [ "$FILE_SIZE_MB" = "0" ]; then
            echo -e "${YELLOW}경고: 백업 파일 크기가 0입니다!${NC}"
            read -p "계속하시겠습니까? (yes/no): " CONFIRM
            if [ "$CONFIRM" != "yes" ]; then
                echo "복원이 취소되었습니다."
                exit 0
            fi
        fi
        
        # 복원 실행
        echo -e "${YELLOW}데이터베이스 복원 중...${NC}"
        echo "백업 파일 크기: ${FILE_SIZE_MB}MB (압축)"
        
        # 복원 진행 (컨테이너 내부에서 처리)
        echo "복원 진행 중..."
        echo "(진행 상황을 보려면 다른 터미널에서 docker logs -f ${CONTAINER_NAME} 실행)"
        
        # 백업 파일을 컨테이너로 복사
        echo "백업 파일을 컨테이너로 복사 중..."
        docker cp "${BACKUP_PATH}/backup.sql.gz" ${CONTAINER_NAME}:/tmp/restore_temp.sql.gz
        
        # 컨테이너 내부에서 복원 실행 (pv 사용)
        if [ "$BACKUP_TYPE" = "all" ]; then
            # 모든 데이터베이스 복원
            docker exec ${CONTAINER_NAME} bash -c "
                cd /tmp && \
                pv restore_temp.sql.gz | \
                zcat | \
                sed 's/DEFINER=[^*]*\*/\*/g' | \
                mariadb -uroot -p'${MARIADB_ROOT_PASSWORD}'
            "
        else
            # 특정 데이터베이스 복원
            docker exec ${CONTAINER_NAME} bash -c "
                cd /tmp && \
                pv restore_temp.sql.gz | \
                zcat | \
                sed 's/DEFINER=[^*]*\*/\*/g' | \
                mariadb -uroot -p'${MARIADB_ROOT_PASSWORD}' ${TARGET_DB}
            "
        fi
        
        # 임시 파일 정리
        docker exec ${CONTAINER_NAME} rm -f /tmp/restore_temp.sql.gz
        
        if [ $? -eq 0 ]; then
            echo ""
            echo -e "${GREEN}✓ 복원이 완료되었습니다${NC}"
            
            # 복원 후 테이블 수 확인
            if [ -n "$TARGET_DB" ]; then
                TABLE_COUNT=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${MARIADB_ROOT_PASSWORD}" -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${TARGET_DB}';" -s 2>/dev/null)
                echo "복원된 테이블 수: $TABLE_COUNT"
            fi
        else
            echo ""
            echo -e "${RED}✗ 복원 중 오류가 발생했습니다${NC}"
            exit 1
        fi
        ;;
    
    "")
        show_help
        ;;
    
    *)
        echo -e "${RED}알 수 없는 명령어: $1${NC}"
        echo ""
        show_help
        exit 1
        ;;
esac