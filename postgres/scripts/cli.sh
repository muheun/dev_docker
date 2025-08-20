#!/bin/bash
# PostgreSQL CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화 (.env 로드 포함)
init_script "PostgreSQL CLI 도구" "$SERVICE_DIR"

# 도움말 표시
show_help() {
    print_header "PostgreSQL CLI 도구"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    print_info "기본 명령어:"
    echo "  sql                     - PostgreSQL 접속 (대화형)"
    echo "  sh                      - 컨테이너 쉘 접속 (root)"
    echo "  logs                    - 컨테이너 로그 보기"
    echo "  status                  - 데이터베이스 상태 확인"
    echo ""
    print_info "예제:"
    echo "  $0 sql                        # .env 기본값으로 접속"
    echo "  $0 sql postgres               # postgres 사용자로 접속"
    echo "  $0 sh                         # 컨테이너 쉘 접속"
    echo ""
    print_info "백업/복원:"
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
        print_section "PostgreSQL 접속 설정"
        echo "1. postgres 관리자 계정으로 접속"
        echo "2. 일반 사용자로 접속 (.env 기본값 사용)"
        echo ""
        read_input "선택" "2" choice
        
        if [ "${choice}" = "1" ]; then
            username="postgres"
            database="postgres"
        else
            # .env 값을 기본값으로 사용
            read_input "사용자명" "$USER" username
            read_input "데이터베이스" "$DB" database
        fi
    elif [ $# -eq 1 ]; then
        # 사용자명만 제공된 경우
        username="$1"
        if [ "$username" = "postgres" ]; then
            database="postgres"
        else
            read_input "데이터베이스" "$DB" database
        fi
    fi
    
    # 접속 실행
    print_info "PostgreSQL에 ${username}으로 접속 중..."
    docker exec -it ${CONTAINER_NAME} psql -U ${username} -d ${database}
}

# 컨테이너 shell 접속 (root 권한)
shell_access() {
    print_info "PostgreSQL 컨테이너에 root 권한으로 접속 중..."
    docker exec -it -u root ${CONTAINER_NAME} bash
}

# 로그 보기
show_logs() {
    docker logs -f ${CONTAINER_NAME}
}

# 상태 확인
check_status() {
    echo "=== 컨테이너 상태 ==="
    docker ps --filter "name=${CONTAINER_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
    
    echo -e "\n=== 데이터베이스 상태 ==="
    docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${DB} -c "
    SELECT version();
    "
    
    echo -e "\n=== 데이터베이스 목록 ==="
    docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${DB} -c "\l"
    
    echo -e "\n=== 사용자 목록 ==="
    docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${DB} -c "\du"
}

# 백업
backup() {
    "$SCRIPT_DIR/backup.sh"
}

# 복원
restore() {
    "$SCRIPT_DIR/restore.sh"
}

# 메인 처리
# 컨테이너 실행 확인
check_container() {
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        print_error "${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!"
        print_info "컨테이너를 먼저 시작하세요: ./scripts/start.sh"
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
    backup)
        backup
        ;;
    restore)
        restore
        ;;
    --help|-h|"")
        show_help
        ;;
    *)
        print_error "알 수 없는 명령어: $1"
        echo ""
        show_help
        exit 1
        ;;
esac