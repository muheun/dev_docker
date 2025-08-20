#!/bin/bash
# MariaDB CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화 (.env 로드 포함)
init_script "MariaDB CLI 도구" "$SERVICE_DIR"

# 도움말 표시
show_help() {
    echo -e "${GREEN}MariaDB CLI 도구${NC}"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    echo -e "${BLUE}기본 명령어:${NC}"
    echo "  sql                     - MariaDB 접속 (대화형)"
    echo "  sh                      - 컨테이너 쉘 접속 (root)"
    echo "  logs                    - 컨테이너 로그 보기"
    echo "  status                  - 데이터베이스 상태 확인"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0 sql                        # .env 기본값으로 접속"
    echo "  $0 sql devuser                # 사용자로 접속 (비밀번호 입력)"
    echo "  $0 sh                         # 컨테이너 쉘 접속"
    echo ""
    echo -e "${BLUE}백업/복원:${NC}"
    echo "  ./scripts/backup.sh           # 백업 실행"
    echo "  ./scripts/restore.sh          # 복원 실행"
}

# SQL 접속 (대화형 입력 지원)
sql_connect() {
    local username="$1"
    local password="$2"
    local database="$3"
    
    # 파라미터 없으면 대화형 모드
    if [ $# -eq 0 ]; then
        print_section "MariaDB 접속 설정"
        echo "1. root 권한으로 접속"
        echo "2. 일반 사용자로 접속 (.env 기본값 사용)"
        echo ""
        read_input "선택" "1" choice
        
        if [ "${choice}" = "2" ]; then
            # .env 값을 기본값으로 사용
            read_input "사용자명" "$USER" username
            read_input "비밀번호" "$PASSWORD" password "true"
            read_input "데이터베이스" "$DATABASE" database
        else
            username="root"
            password="$ROOT_PASSWORD"
            database=""
        fi
    elif [ $# -eq 1 ]; then
        # 사용자명만 제공된 경우 - 나머지는 대화형
        username="$1"
        read_input "비밀번호" "$PASSWORD" password "true"
        read_input "데이터베이스" "$DATABASE" database
    elif [ $# -eq 2 ]; then
        username="$1"
        password="$2"
        read_input "데이터베이스" "$DATABASE" database
    fi
    
    # 접속 실행
    local db_option=""
    [ -n "$database" ] && db_option="$database"
    
    print_info "MariaDB에 ${username}으로 접속 중..."
    docker exec -it ${CONTAINER_NAME} mariadb -u${username} -p${password} ${db_option}
}

# 컨테이너 shell 접속 (root 권한)
shell_access() {
    print_info "MariaDB 컨테이너에 root 권한으로 접속 중..."
    docker exec -it -u root ${CONTAINER_NAME} bash
}

# 로그 보기
show_logs() {
    echo -e "${BLUE}컨테이너 로그를 표시합니다...${NC}"
    docker logs -f ${CONTAINER_NAME}
}

# 상태 확인
check_status() {
    echo -e "${GREEN}데이터베이스 상태 확인...${NC}"
    echo ""
    
    # 컨테이너 상태
    if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${GREEN}✓ 컨테이너가 실행 중입니다${NC}"
        echo ""
        echo -e "${BLUE}컨테이너 상태:${NC}"
        docker ps --filter "name=${CONTAINER_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
        
        echo ""
        echo -e "${BLUE}데이터베이스 상태:${NC}"
        docker exec ${CONTAINER_NAME} mariadb -uroot -p${ROOT_PASSWORD} -e "
        SELECT VERSION() as 'MariaDB Version';
        SHOW DATABASES;
        SELECT Host, User FROM mysql.user WHERE User NOT IN ('mariadb.sys', 'mysql');
        "
    else
        echo -e "${RED}✗ 컨테이너가 실행되지 않습니다${NC}"
        echo ""
        echo "컨테이너를 시작하려면: ./scripts/start.sh"
    fi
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
case "$1" in
    sql)
        check_container
        shift
        sql_connect "$@"
        ;;
    shell|sh)
        check_container
        shell_access
        ;;
    logs)
        show_logs
        ;;
    status)
        check_status
        ;;
    --help|-h)
        show_help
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