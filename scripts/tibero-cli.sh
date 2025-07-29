#!/bin/bash
# Tibero CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# .env 파일 로드 (존재하는 경우)
ENV_FILE="$(dirname "$0")/../.env"
if [ -f "$ENV_FILE" ]; then
    # .env 파일에서 TIBERO1_ 로 시작하는 변수만 로드
    export $(grep -E '^TIBERO1_' "$ENV_FILE" | xargs)
fi

# 컨테이너 이름
CONTAINER_NAME="${TIBERO1_CONTAINER_NAME:-dev-tibero1}"

# 백업 기본 디렉토리 (환경변수로 변경 가능)
BACKUP_BASE_DIR="${TIBERO1_BACKUP_DIR:-./tibero/dump}"

# Tibero 환경변수 설정 (기본값 포함)
TIBERO_SID="${TIBERO1_SID:-devdb}"
TIBERO_USER="${TIBERO1_USER:-devuser}"
TIBERO_PASSWORD="${TIBERO1_PASSWORD:-dev123!}"

# 도움말 표시
show_help() {
    echo -e "${GREEN}Tibero CLI 도구${NC}"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    echo "기본 명령어:"
    echo "  sql [user/pass]  - tbsql 실행 (기본: sys/tibero)"
    echo "  shell            - 컨테이너 bash 쉘 접속"
    echo "  status           - 데이터베이스 상태 확인"
    echo "  start/stop       - 데이터베이스 시작/중지"
    echo "  logs             - 컨테이너 로그 보기"
    echo ""
    echo "백업/복원:"
    echo "  backup [user]    - 사용자 스키마 백업"
    echo "  backup list      - 백업 목록 보기"
    echo "  restore          - 대화형 복원"
    echo "  restore <path>   - 특정 백업 복원"
    echo ""
    echo "예제:"
    echo "  $0 sql                     # sys로 SQL 접속"
    echo "  $0 sql devuser/dev123!     # 특정 사용자로 접속"
    echo "  $0 backup                  # 기본 사용자 백업"
    echo "  $0 restore                 # 대화형 복원"
}

# 컨테이너 실행 확인
check_container() {
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
        echo "컨테이너를 먼저 시작하세요:"
        echo "  ./scripts/start.sh tibero"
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
        echo -e "${BLUE}Tibero 컨테이너에 접속합니다...${NC}"
        docker exec -it -u root ${CONTAINER_NAME} su - tibero
        ;;
    
    root)
        check_container
        echo -e "${YELLOW}Root 권한으로 컨테이너에 접속합니다...${NC}"
        docker exec -it ${CONTAINER_NAME} bash
        ;;
    
    sql)
        check_container
        USER_PASS="${2:-sys/tibero}"
        echo -e "${BLUE}tbsql에 접속합니다 (${USER_PASS%/*})...${NC}"
        docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "tbsql ${USER_PASS}"
        ;;
    
    status)
        check_container
        echo -e "${GREEN}데이터베이스 상태 확인...${NC}"
        echo ""
        # 프로세스 확인
        if docker exec ${CONTAINER_NAME} pgrep -f "tbsvr" > /dev/null; then
            echo -e "${GREEN}✓ Tibero 프로세스가 실행 중입니다${NC}"
            echo ""
            
            # 프로세스 수 확인
            PROC_COUNT=$(docker exec ${CONTAINER_NAME} pgrep -f "tbsvr" | wc -l)
            echo -e "${BLUE}프로세스 수${NC}: ${PROC_COUNT}개"
            
            # 메모리 사용량 (전체 합계만 표시)
            MEM_USAGE=$(docker exec ${CONTAINER_NAME} ps aux | grep tbsvr | grep -v grep | awk '{sum += $6} END {printf "%.2f", sum/1024}')
            echo -e "${BLUE}메모리 사용량${NC}: ${MEM_USAGE} MB"
            
            # 연결 상태 - 간단한 테스트
            if docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo -e 'SELECT 1 FROM DUAL;\nEXIT;' | tbsql -s sys/tibero" > /dev/null 2>&1; then
                echo -e "${BLUE}데이터베이스 상태${NC}: ${GREEN}온라인${NC}"
                
                # 포트 리스닝 확인
                if docker exec ${CONTAINER_NAME} netstat -tln 2>/dev/null | grep -q ":8629"; then
                    echo -e "${BLUE}포트 상태${NC}: ${GREEN}8629 리스닝${NC}"
                else
                    echo -e "${BLUE}포트 상태${NC}: ${YELLOW}확인 불가${NC}"
                fi
            else
                echo -e "${BLUE}데이터베이스 상태${NC}: ${RED}오프라인${NC}"
            fi
            
            # 로그 파일 위치 안내
            echo ""
            echo -e "${BLUE}로그 파일 위치${NC}:"
            echo "  컨테이너 로그: docker logs dev-tibero"
            echo "  Tibero 로그: /opt/tibero/instance/devdb/log/"
        else
            echo -e "${RED}✗ Tibero 프로세스가 실행되지 않습니다${NC}"
            echo ""
            echo "데이터베이스를 시작하려면: $0 start"
        fi
        ;;
    
    start)
        check_container
        echo -e "${GREEN}데이터베이스를 시작합니다...${NC}"
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "tbboot"
        ;;
    
    stop)
        check_container
        echo -e "${YELLOW}데이터베이스를 중지합니다...${NC}"
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "tbdown immediate"
        ;;
    
    restart)
        check_container
        echo -e "${YELLOW}데이터베이스를 재시작합니다...${NC}"
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "tbdown immediate && sleep 2 && tbboot"
        ;;
    
    logs)
        shift
        echo -e "${BLUE}컨테이너 로그를 표시합니다...${NC}"
        docker logs "$@" ${CONTAINER_NAME}
        ;;
    
    ps)
        check_container
        echo -e "${GREEN}Tibero 프로세스 확인...${NC}"
        docker exec ${CONTAINER_NAME} ps aux | grep -E "(tbsvr|tibero)" | grep -v grep
        ;;
    
    env)
        check_container
        echo -e "${GREEN}Tibero 환경변수...${NC}"
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "env | grep -E '(TB_|TIBERO)' | sort"
        ;;
    
    exec)
        check_container
        shift
        if [ $# -eq 0 ]; then
            echo -e "${RED}오류: 실행할 명령어를 지정하세요${NC}"
            exit 1
        fi
        docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "$*"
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
                            if [ -f "${dir}backup.dat" ]; then
                                ACTUAL_SIZE=$(du -h "${dir}backup.dat" | cut -f1)
                                DIR_SIZE=$(du -sh "$dir" | cut -f1)
                                
                                # JSON에서 정보 읽기
                                USERNAME=$(grep '"username"' "${dir}backup_info.json" | cut -d'"' -f4)
                                DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                                CHARSET=$(grep '"character_set"' "${dir}backup_info.json" | cut -d'"' -f4)
                                
                                echo "  $dirname"
                                echo "    사용자: $USERNAME"
                                echo "    날짜: $DATE"
                                echo "    캐릭터셋: ${CHARSET:-N/A}"
                                echo "    백업 파일: $ACTUAL_SIZE (디렉토리 전체: $DIR_SIZE)"
                                echo ""
                            else
                                echo "  $dirname - ${RED}백업 파일 없음!${NC}"
                                echo ""
                            fi
                        else
                            # 폴더만 있는 경우
                            echo "  $dirname"
                        fi
                    fi
                done 2>/dev/null || echo "백업이 없습니다."
            else
                echo "백업 디렉토리가 없습니다."
            fi
            exit 0
        fi
        
        # 사용자명 확인 (기본값: .env의 TIBERO_USER)
        USERNAME="${1:-$TIBERO_USER}"
        
        # 패스워드 설정
        if [ "$USERNAME" = "$TIBERO_USER" ]; then
            # .env의 사용자인 경우 .env의 패스워드 사용
            USER_PASSWORD="$TIBERO_PASSWORD"
        else
            # 다른 사용자인 경우 패스워드 입력
            echo -e "${YELLOW}사용자 $USERNAME의 패스워드를 입력하세요:${NC}"
            read -s USER_PASSWORD
            echo ""
        fi
        
        # 백업 폴더 생성
        TIMESTAMP=$(date +%Y%m%d_%H%M%S)
        BACKUP_DIR="${BACKUP_BASE_DIR}/${TIMESTAMP}_${USERNAME}"
        mkdir -p "${BACKUP_DIR}"
        
        echo -e "${BLUE}백업 시작: ${USERNAME}${NC}"
        echo "백업 위치: ${BACKUP_DIR}"
        echo ""
        
        # 1. 바이너리 백업 (dat 파일)
        echo -e "${YELLOW}1. 바이너리 백업 중...${NC}"
        
        # 백업 폴더명에서 타임스탬프 추출
        BACKUP_TIMESTAMP=$(basename "${BACKUP_DIR}")
        
        # tbexport 실행 (고유한 파일명 사용)
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "
            tbexport username=${USERNAME} password=${USER_PASSWORD} sid=${TIBERO_SID} \
            file=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.dat \
            log=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.log \
            USER=${USERNAME}
        "
        
        if [ $? -eq 0 ]; then
            # 백업 파일을 올바른 위치로 이동
            mv "./tibero/dump/backup_${BACKUP_TIMESTAMP}.dat" "${BACKUP_DIR}/backup.dat"
            mv "./tibero/dump/backup_${BACKUP_TIMESTAMP}.log" "${BACKUP_DIR}/backup.log"
            
            echo -e "${GREEN}✓ 바이너리 백업 완료${NC}"
        else
            echo -e "${RED}✗ 바이너리 백업 실패${NC}"
            # 로그 내용 표시
            cat "./tibero/dump/backup_${BACKUP_TIMESTAMP}.log" 2>/dev/null | tail -20
            exit 1
        fi
        
        # 2. 백업 정보 파일 생성
        echo ""
        echo -e "${YELLOW}2. 백업 정보 생성 중...${NC}"
        
        # 백업 파일 크기 확인
        BACKUP_SIZE=$(du -h "${BACKUP_DIR}/backup.dat" 2>/dev/null | cut -f1 || echo "N/A")
        
        # 현재 데이터베이스 캐릭터셋 확인
        DB_CHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')
        DB_NCHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_NCHAR_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')
        
        # backup.log에서 export 캐릭터셋 확인
        EXPORT_CHARSET=$(grep "Export character set:" "${BACKUP_DIR}/backup.log" 2>/dev/null | cut -d: -f2 | tr -d ' ' | tr -d '-' || echo "$DB_CHARSET")
        EXPORT_NCHARSET=$(grep "Export national character set:" "${BACKUP_DIR}/backup.log" 2>/dev/null | cut -d: -f2 | tr -d ' ' | tr -d '-' || echo "$DB_NCHARSET")
        
        cat > "${BACKUP_DIR}/backup_info.json" << EOF
{
  "backup_date": "$(date -Iseconds)",
  "username": "${USERNAME}",
  "backup_type": "full_user",
  "tibero_version": "7.2.3",
  "backup_dir": "${BACKUP_DIR}",
  "backup_size": "${BACKUP_SIZE}",
  "character_set": "${EXPORT_CHARSET}",
  "national_character_set": "${EXPORT_NCHARSET}",
  "source_db_charset": "${DB_CHARSET}",
  "source_db_ncharset": "${DB_NCHARSET}",
  "files": {
    "binary": "backup.dat",
    "log": "backup.log"
  }
}
EOF
        
        # 임시 파일 정리는 이미 완료됨
        
        echo ""
        echo -e "${GREEN}✓ 백업이 완료되었습니다!${NC}"
        echo "백업 위치: ${BACKUP_DIR}"
        echo ""
        echo "백업 내용:"
        ls -la "${BACKUP_DIR}/"
        ;;
    
    restore|import)
        check_container
        shift
        
        # 백업 폴더가 지정되지 않은 경우 - 대화형 모드
        if [ -z "$1" ]; then
            echo -e "${GREEN}사용 가능한 백업:${NC}"
            echo ""
            
            if [ ! -d "${BACKUP_BASE_DIR}" ]; then
                echo -e "${RED}백업 디렉토리가 없습니다.${NC}"
                echo "먼저 백업을 수행하세요: $0 backup <username>"
                exit 1
            fi
            
            # 백업 폴더 목록
            BACKUP_DIRS=()
            i=1
            for dir in ${BACKUP_BASE_DIR}/*/; do
                if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ]; then
                    dirname=$(basename "$dir")
                    # backup_info.json에서 정보 읽기
                    USERNAME=$(grep '"username"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4)
                    
                    # 실제 파일 크기 확인
                    if [ -f "${dir}backup.dat" ]; then
                        ACTUAL_SIZE=$(du -h "${dir}backup.dat" | cut -f1)
                        SIZE_INFO="백업 파일: $ACTUAL_SIZE"
                    else
                        SIZE_INFO="${RED}백업 파일 없음!${NC}"
                    fi
                    
                    echo "  $i) $dirname"
                    echo "     사용자: $USERNAME"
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
            
            echo ""
            echo -e "${YELLOW}선택된 백업: ${BACKUP_FOLDER}${NC}"
            echo "복원 옵션:"
            echo "  1) 전체 복원 (동일 사용자)"
            echo "  2) 사용자 재매핑 복원"
            read -p "선택하세요 (1-2, 취소: 0): " RESTORE_OPTION
            
            case "$RESTORE_OPTION" in
                1) RESTORE_MODE="full" ;;
                2) 
                    read -p "원본 사용자: " FROM_USER
                    read -p "대상 사용자: " TO_USER
                    RESTORE_MODE="remap"
                    ;;
                0|"")
                    echo "복원이 취소되었습니다."
                    exit 0
                    ;;
                *)
                    echo -e "${RED}잘못된 선택입니다.${NC}"
                    exit 1
                    ;;
            esac
            
            # 백업 폴더 경로 설정 (아직 정의되지 않은 상태)
            TEMP_BACKUP_PATH="${BACKUP_BASE_DIR}/${BACKUP_FOLDER}"
            
            # backup_info.json에서 캐릭터셋 정보 확인
            BACKUP_CHARSET=""
            if [ -f "${TEMP_BACKUP_PATH}/backup_info.json" ]; then
                # JSON에서 character_set 값 추출
                BACKUP_CHARSET=$(grep '"character_set"' "${TEMP_BACKUP_PATH}/backup_info.json" | cut -d'"' -f4)
                if [ -z "$BACKUP_CHARSET" ] && [ -f "${TEMP_BACKUP_PATH}/backup.log" ]; then
                    # JSON에 없으면 로그에서 확인 (구버전 호환)
                    BACKUP_CHARSET=$(grep "Export character set:" "${TEMP_BACKUP_PATH}/backup.log" | cut -d: -f2 | tr -d ' ' | tr -d '-')
                fi
                if [ -n "$BACKUP_CHARSET" ]; then
                    echo -e "${BLUE}백업 캐릭터셋: ${BACKUP_CHARSET}${NC}"
                fi
            fi
            
            # 현재 데이터베이스 캐릭터셋 확인
            CURRENT_CHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')
            if [ -n "$CURRENT_CHARSET" ]; then
                echo -e "${BLUE}현재 데이터베이스 캐릭터셋: ${CURRENT_CHARSET}${NC}"
            fi
            echo ""
        else
            BACKUP_FOLDER="$1"
            shift
            RESTORE_MODE="${1:-full}"
        fi
        
        # 백업 폴더 확인
        BACKUP_PATH="${BACKUP_BASE_DIR}/${BACKUP_FOLDER}"
        if [ ! -d "$BACKUP_PATH" ]; then
            echo -e "${RED}오류: 백업 폴더를 찾을 수 없습니다: ${BACKUP_FOLDER}${NC}"
            echo "사용 가능한 백업: $0 backup list"
            exit 1
        fi
        
        # 백업 파일 존재 확인
        if [ ! -f "${BACKUP_PATH}/backup.dat" ]; then
            echo -e "${RED}오류: 백업 파일이 없습니다: ${BACKUP_PATH}/backup.dat${NC}"
            exit 1
        fi
        
        # 백업 파일 크기 확인
        FILE_SIZE=$(stat -c%s "${BACKUP_PATH}/backup.dat" 2>/dev/null || stat -f%z "${BACKUP_PATH}/backup.dat" 2>/dev/null)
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
        
        # 백업 정보 읽기
        if [ -f "${BACKUP_PATH}/backup_info.json" ]; then
            BACKUP_USER=$(grep '"username"' "${BACKUP_PATH}/backup_info.json" | cut -d'"' -f4)
        fi
        
        echo ""
        case "$RESTORE_MODE" in
            remap)
                echo -e "${BLUE}사용자 재매핑 복원: ${FROM_USER} → ${TO_USER}${NC}"
                echo "백업: ${BACKUP_FOLDER}"
                
                # 대상 사용자 패스워드 입력
                echo -e "${YELLOW}대상 사용자 ${TO_USER}의 패스워드를 입력하세요:${NC}"
                read -s TO_PASSWORD
                echo ""
                
                LOG_FILE="restore_$(date +%Y%m%d_%H%M%S).log"
                docker exec -u root ${CONTAINER_NAME} su - tibero -c "
                    tbimport username=${TO_USER} password=${TO_PASSWORD} sid=${TIBERO_SID} \
                    file=/opt/tibero/dump/${BACKUP_FOLDER}/backup.dat \
                    log=/opt/tibero/dump/${BACKUP_FOLDER}/${LOG_FILE} \
                    fromuser=${FROM_USER} touser=${TO_USER} \
                    ignore=y
                "
                ;;
            
            full|*)
                echo -e "${BLUE}전체 복원 시작...${NC}"
                echo "백업: ${BACKUP_FOLDER}"
                echo "원본 사용자: ${BACKUP_USER}"
                
                # 사용자 패스워드 입력 받기
                if [ "$BACKUP_USER" != "$TIBERO_USER" ]; then
                    echo -e "${YELLOW}사용자 $BACKUP_USER의 패스워드를 입력하세요:${NC}"
                    read -s RESTORE_PASSWORD
                    echo ""
                else
                    RESTORE_PASSWORD="$TIBERO_PASSWORD"
                fi
                
                LOG_FILE="restore_$(date +%Y%m%d_%H%M%S).log"
                docker exec -u root ${CONTAINER_NAME} su - tibero -c "
                    tbimport username=${BACKUP_USER} password=${RESTORE_PASSWORD} sid=${TIBERO_SID} \
                    file=/opt/tibero/dump/${BACKUP_FOLDER}/backup.dat \
                    log=/opt/tibero/dump/${BACKUP_FOLDER}/${LOG_FILE} \
                    USER=${BACKUP_USER} \
                    ignore=y
                "
                ;;
        esac
        
        if [ $? -eq 0 ]; then
            echo ""
            echo -e "${GREEN}✓ 복원이 완료되었습니다${NC}"
        else
            echo ""
            echo -e "${RED}✗ 복원 중 오류가 발생했습니다${NC}"
            if [ -f "${BACKUP_PATH}/${LOG_FILE}" ]; then
                echo "로그 확인: ${BACKUP_PATH}/${LOG_FILE}"
            fi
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