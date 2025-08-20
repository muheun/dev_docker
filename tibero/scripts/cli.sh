#!/bin/bash
# Tibero CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화
init_script "Tibero CLI 도구" "$SERVICE_DIR"

# 도움말 표시
show_help() {
    print_header "Tibero CLI 도구"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    print_info "기본 명령어:"
    echo "  sql              - tbsql 접속 (대화형)"
    echo "  sh               - 컨테이너 쉘 접속 (root)"
    echo "  status           - 데이터베이스 상태 확인"
    echo "  start/stop       - 데이터베이스 시작/중지"
    echo "  restart          - 데이터베이스 재시작"
    echo "  logs             - 컨테이너 로그 보기"
    echo "  ps               - Tibero 프로세스 확인"
    echo "  env              - Tibero 환경변수 확인"
    echo "  exec [cmd]       - Tibero 사용자로 명령 실행"
    echo ""
    print_info "예제:"
    echo "  $0 sql                     # .env 기본값으로 접속"
    echo "  $0 sql sys/tibero          # sys 사용자로 접속"
    echo "  $0 sh                      # 컨테이너 쉘 접속"
    echo ""
    print_info "백업/복원:"
    echo "  ./scripts/backup.sh        # 백업 실행"
    echo "  ./scripts/restore.sh       # 복원 실행"
}

# SQL 접속 (대화형 입력 지원)
sql_connect() {
    local user_pass="$1"
    
    # 파라미터 없으면 대화형 모드
    if [ $# -eq 0 ]; then
        print_section "Tibero tbsql 접속 설정"
        echo "1. sys - 시스템 관리자 (sys/tibero)"
        echo "2. 일반 사용자 (.env 기본값 사용)"
        echo ""
        read_input "선택" "2" choice
        
        case "$choice" in
            1)
                user_pass="sys/tibero"
                ;;
            2)
                # .env 값을 기본값으로 사용
                local username password
                read_input "사용자명" "$USER" username
                read_input "비밀번호" "$PASSWORD" password "true"
                if [ -n "$username" ] && [ -n "$password" ]; then
                    user_pass="${username}/${password}"
                else
                    print_error "사용자명과 비밀번호를 모두 입력해야 합니다."
                    return 1
                fi
                ;;
            *)
                print_error "잘못된 선택입니다."
                return 1
                ;;
        esac
    fi
    
    # 기본값 설정
    user_pass="${user_pass:-sys/tibero}"
    local username="${user_pass%/*}"
    
    # 접속 실행
    print_info "tbsql에 ${username}으로 접속합니다..."
    docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "tbsql ${user_pass}"
}

# 컨테이너 shell 접속 (root 권한)
shell_access() {
    print_info "Tibero 컨테이너에 root 권한으로 접속 중..."
    docker exec -it ${CONTAINER_NAME} bash
}

# 데이터베이스 상태 확인
show_database_status() {
    print_section "데이터베이스 상태 확인"
    
    # 프로세스 확인
    if docker exec ${CONTAINER_NAME} pgrep -f "tbsvr" > /dev/null; then
        print_success "Tibero 프로세스가 실행 중입니다"
        echo ""
        
        # 프로세스 수 확인
        PROC_COUNT=$(docker exec ${CONTAINER_NAME} pgrep -f "tbsvr" | wc -l)
        print_info "프로세스 수: ${PROC_COUNT}개"
        
        # 메모리 사용량 (전체 합계만 표시)
        MEM_USAGE=$(docker exec ${CONTAINER_NAME} ps aux | grep tbsvr | grep -v grep | awk '{sum += $6} END {printf "%.2f", sum/1024}')
        print_info "메모리 사용량: ${MEM_USAGE} MB"
        
        # 연결 상태 - 간단한 테스트
        if docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo -e 'SELECT 1 FROM DUAL;\nEXIT;' | tbsql -s sys/tibero" > /dev/null 2>&1; then
            print_info "데이터베이스 상태: 온라인"
            
            # 포트 리스닝 확인
            if docker exec ${CONTAINER_NAME} netstat -tln 2>/dev/null | grep -q ":8629"; then
                print_info "포트 상태: 8629 리스닝"
            else
                print_warning "포트 상태: 확인 불가"
            fi
        else
            print_warning "데이터베이스 상태: 오프라인"
        fi
        
        # 로그 파일 위치 안내
        echo ""
        print_info "로그 파일 위치:"
        echo "  컨테이너 로그: docker logs ${CONTAINER_NAME}"
        echo "  Tibero 로그: /opt/tibero/instance/${SID}/log/"
    else
        print_error "Tibero 프로세스가 실행되지 않습니다"
        echo ""
        echo "데이터베이스를 시작하려면: $0 start"
    fi
}

# 명령어 처리
case "$1" in
    --help|-h)
        show_help
        ;;
    
    shell|sh)
        check_container "$CONTAINER_NAME"
        shell_access
        ;;
    
    sql)
        check_container "$CONTAINER_NAME"
        shift
        sql_connect "$@"
        ;;
    
    status)
        check_container "$CONTAINER_NAME"
        show_database_status
        ;;
    
    start)
        check_container "$CONTAINER_NAME"
        print_info "데이터베이스를 시작합니다..."
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "tbboot"
        ;;
    
    stop)
        check_container "$CONTAINER_NAME"
        print_warning "데이터베이스를 중지합니다..."
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "tbdown immediate"
        ;;
    
    restart)
        check_container "$CONTAINER_NAME"
        print_warning "데이터베이스를 재시작합니다..."
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "tbdown immediate && sleep 2 && tbboot"
        ;;
    
    logs)
        shift
        print_info "컨테이너 로그를 표시합니다..."
        docker logs "$@" ${CONTAINER_NAME}
        ;;
    
    ps)
        check_container "$CONTAINER_NAME"
        print_info "Tibero 프로세스 확인..."
        docker exec ${CONTAINER_NAME} ps aux | grep -E "(tbsvr|tibero)" | grep -v grep
        ;;
    
    env)
        check_container "$CONTAINER_NAME"
        print_info "Tibero 환경변수..."
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "env | grep -E '(TB_|TIBERO)' | sort"
        ;;
    
    exec)
        check_container "$CONTAINER_NAME"
        shift
        if [ $# -eq 0 ]; then
            print_error "실행할 명령어를 지정하세요"
            exit 1
        fi
        print_info "명령어 실행: $*"
        docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "$*"
        ;;
    
    
    "")
        show_help
        ;;
    
    *)
        print_error "알 수 없는 명령어: $1"
        echo ""
        show_help
        exit 1
        ;;
esac