#!/bin/bash
# Tibero 복원 스크립트 - 백업 복원 및 사용자 재매핑

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
fi

# 기본값 설정
CONTAINER_NAME="${CONTAINER_NAME:-dev-tibero1}"
BACKUP_DIR="${BACKUP_DIR:-$SERVICE_DIR/dump}"

# 사용법 표시
show_usage() {
    echo -e "${GREEN}Tibero 복원 도구${NC}"
    echo ""
    echo "사용법: $0 [옵션] [백업_폴더]"
    echo ""
    echo -e "${BLUE}옵션:${NC}"
    echo "  [백업_폴더]    특정 백업 폴더로 직접 복원"
    echo "  -h|--help       이 도움말 표시"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0                            # 대화형 모드로 복원"
    echo "  $0 20241230_010203_devuser    # 특정 백업 폴더 복원"
    echo ""
    echo -e "${BLUE}복원 옵션:${NC}"
    echo "  - 전체 복원: 동일 사용자로 복원"
    echo "  - 사용자 재매핑: 다른 사용자로 복원"
}

# 컨테이너 실행 확인
check_container() {
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
        echo "컨테이너를 먼저 시작하세요:"
        echo "  ./scripts/start.sh"
        exit 1
    fi
}

# 메인 처리
# help 옵션 처리
if [ "$1" = "help" ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
    show_usage
    exit 0
fi

check_container

# 백업 폴더가 지정되지 않은 경우 - 대화형 모드
if [ -z "$1" ]; then
    echo -e "${GREEN}사용 가능한 백업:${NC}"
    echo ""
    
    if [ ! -d "${BACKUP_DIR}" ]; then
        echo -e "${RED}백업 디렉토리가 없습니다.${NC}"
        echo "먼저 백업을 수행하세요: ./scripts/backup.sh <username>"
        exit 1
    fi
    
    # 백업 폴더 목록
    BACKUP_DIRS=()
    i=1
    for dir in ${BACKUP_DIR}/*/; do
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
    
    # 백업 폴더 경로 설정
    TEMP_BACKUP_PATH="${BACKUP_DIR}/${BACKUP_FOLDER}"
    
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
BACKUP_PATH="${BACKUP_DIR}/${BACKUP_FOLDER}"
if [ ! -d "$BACKUP_PATH" ]; then
    echo -e "${RED}오류: 백업 폴더를 찾을 수 없습니다: ${BACKUP_FOLDER}${NC}"
    echo "사용 가능한 백업: ./scripts/backup.sh list"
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
            tbimport username=${TO_USER} password=${TO_PASSWORD} sid=${SID} \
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
        if [ "$BACKUP_USER" != "$USER" ]; then
            echo -e "${YELLOW}사용자 $BACKUP_USER의 패스워드를 입력하세요:${NC}"
            read -s RESTORE_PASSWORD
            echo ""
        else
            RESTORE_PASSWORD="$PASSWORD"
        fi
        
        LOG_FILE="restore_$(date +%Y%m%d_%H%M%S).log"
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "
            tbimport username=${BACKUP_USER} password=${RESTORE_PASSWORD} sid=${SID} \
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