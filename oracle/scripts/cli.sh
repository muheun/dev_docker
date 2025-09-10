#!/bin/bash

# Oracle CLI 헬퍼 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Oracle CLI" "$SERVICE_DIR"

# Oracle 접속 기본값 주입 (미설정 시 안전한 기본값 사용)
ORACLE_HOST="${ORACLE_HOST:-localhost}"
ORACLE_PORT="${ORACLE_PORT:-1521}"
ORACLE_SERVICE_NAME="${ORACLE_SERVICE_NAME:-XE}"
ORACLE_SID="${ORACLE_SID:-XE}"

# Oracle 명령어 실행을 위한 헬퍼 함수
exec_oracle() {
    docker exec ${1} bash -l -c "${2}"
}

exec_oracle_it() {
    docker exec -it ${1} bash -l -c "${2}"
}

# 대화형 메뉴 함수
show_interactive_menu() {
    while true; do
        print_section "Oracle CLI 도구"
        echo "1) SQL*Plus 접속"
        echo "2) 쉘 접속 (root)"
        echo "3) 데이터베이스 관리"
        echo "4) 시스템 정보"
        echo "5) Oracle 관리"
        echo "6) 백업/복원"
        echo "0) 종료"
        echo ""
        
        local choice
        read_input "선택" "0" choice
        
        case "$choice" in
            1) sql_connect ;;
            2) shell_access ;;
            3) show_db_management_menu ;;
            4) show_system_info_menu ;;
            5) show_oracle_management_menu ;;
            6) show_backup_menu ;;
            0) 
                print_info "Oracle CLI를 종료합니다."
                exit 0
                ;;
            *)
                print_error "잘못된 선택입니다."
                ;;
        esac
        
        echo ""
        read -p "계속하려면 Enter를 누르세요..."
        echo ""
    done
}



# 데이터베이스 관리 메뉴
show_db_management_menu() {
    print_section "데이터베이스 관리"
    echo "1) 상태 확인"
    echo "2) 데이터베이스 시작"
    echo "3) 데이터베이스 중지"
    echo "4) 데이터베이스 재시작"
    echo "0) 뒤로"
    echo ""
    
    local choice
    read_input "선택" "0" choice
    
    case "$choice" in
        1) show_database_status ;;
        2) 
            print_info "데이터베이스를 시작합니다..."
            exec_oracle ${CONTAINER_NAME} "sqlplus sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
STARTUP;
EXIT;
EOF"
            ;;
        3)
            if confirm "데이터베이스를 중지하시겠습니까?" "N"; then
                print_info "데이터베이스를 중지합니다..."
                exec_oracle ${CONTAINER_NAME} "sqlplus sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
SHUTDOWN IMMEDIATE;
EXIT;
EOF"
            fi
            ;;
        4)
            if confirm "데이터베이스를 재시작하시겠습니까?" "N"; then
                print_info "데이터베이스를 재시작합니다..."
                exec_oracle ${CONTAINER_NAME} "sqlplus sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
SHUTDOWN IMMEDIATE;
STARTUP;
EXIT;
EOF"
            fi
            ;;
        0) return ;;
        *) print_error "잘못된 선택입니다." ;;
    esac
}

# 시스템 정보 메뉴
show_system_info_menu() {
    print_section "시스템 정보"
    echo "1) 컨테이너 로그"
    echo "2) Oracle 프로세스"
    echo "3) 환경변수"
    echo "4) 명령어 실행"
    echo "0) 뒤로"
    echo ""
    
    local choice
    read_input "선택" "0" choice
    
    case "$choice" in
        1)
            print_info "컨테이너 로그를 표시합니다..."
            docker logs ${CONTAINER_NAME}
            ;;
        2)
            print_info "Oracle 프로세스 확인..."
            docker exec ${CONTAINER_NAME} ps aux | grep -E "(xe_|oracle)" | grep -v grep
            ;;
        3)
            print_info "Oracle 환경변수..."
            docker exec ${CONTAINER_NAME} env | grep -E '(ORACLE|NLS|PATH|LD_LIBRARY)' | sort
            ;;
        4)
            local command
            read_input "실행할 명령어" "" command
            if [ -n "$command" ]; then
                exec_oracle_it ${CONTAINER_NAME} "$command"
            else
                print_error "명령어를 입력해주세요."
            fi
            ;;
        0) return ;;
        *) print_error "잘못된 선택입니다." ;;
    esac
}

# Oracle 관리 메뉴
show_oracle_management_menu() {
    print_section "Oracle 관리"
    echo "1) 활성 세션 목록"
    echo "2) 테이블스페이스 상태"
    echo "3) 메모리 사용 현황"
    echo "4) 테이블 락 확인"
    echo "0) 뒤로"
    echo ""
    
    local choice
    read_input "선택" "0" choice
    
    case "$choice" in
        1)
            print_info "활성 세션 목록..."
            docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
                echo \"SELECT SID, SERIAL#, USERNAME, STATUS, PROGRAM FROM V\\$SESSION WHERE STATUS = 'ACTIVE' AND USERNAME IS NOT NULL ORDER BY SID;\" | \
                sqlplus -s / as sysdba\""
            ;;
        2)
            print_info "테이블스페이스 상태..."
            docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
                echo 'SELECT TABLESPACE_NAME, ROUND(BYTES/(1024*1024),2) MB_SIZE, ROUND((BYTES-FREE_BYTES)/(1024*1024),2) MB_USED, ROUND(((BYTES-FREE_BYTES)/BYTES)*100,2) PCT_USED FROM (SELECT TABLESPACE_NAME, SUM(BYTES) BYTES FROM DBA_DATA_FILES GROUP BY TABLESPACE_NAME) DF LEFT JOIN (SELECT TABLESPACE_NAME, SUM(BYTES) BYTES FROM DBA_FREE_SPACE GROUP BY TABLESPACE_NAME) FS ON DF.TABLESPACE_NAME = FS.TABLESPACE_NAME) ORDER BY PCT_USED DESC;' | \
                sqlplus -s / as sysdba\""
            ;;
        3)
            print_info "메모리 사용 현황..."
            print_section "SGA 정보"
            docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
                echo 'SELECT NAME, VALUE/(1024*1024) MB FROM V\$SGA ORDER BY VALUE DESC;' | \
                sqlplus -s / as sysdba\"" 2>/dev/null
            echo ""
            print_section "프로세스 메모리"
            docker exec ${CONTAINER_NAME} ps aux | grep xe_ | grep -v grep | awk '{sum += $6} END {printf "총 메모리 사용량: %.2f MB\n", sum/1024}' 2>/dev/null || echo "메모리 정보를 가져올 수 없습니다."
            ;;
        4)
            print_info "테이블 락 확인..."
            docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
                echo 'SELECT S.SID, S.SERIAL#, S.USERNAME, O.OBJECT_NAME, L.LOCKED_MODE FROM V\$LOCKED_OBJECT L, V\$SESSION S, DBA_OBJECTS O WHERE L.SESSION_ID = S.SID AND L.OBJECT_ID = O.OBJECT_ID ORDER BY S.SID;' | \
                sqlplus -s / as sysdba\""
            ;;
        0) return ;;
        *) print_error "잘못된 선택입니다." ;;
    esac
}

# 백업/복원 메뉴
show_backup_menu() {
    print_section "백업/복원"
    echo "1) 백업 실행"
    echo "2) 복원 실행"
    echo "0) 뒤로"
    echo ""
    
    local choice
    read_input "선택" "0" choice
    
    case "$choice" in
        1)
            print_info "백업 스크립트를 실행합니다..."
            "${SCRIPT_DIR}/backup.sh"
            ;;
        2)
            print_info "복원 스크립트를 실행합니다..."
            "${SCRIPT_DIR}/restore.sh"
            ;;
        0) return ;;
        *) print_error "잘못된 선택입니다." ;;
    esac
}

# SQL 접속 (대화형 입력 지원)
sql_connect() {
    local username="$1"
    local password="$2"
    
    # 파라미터 없으면 대화형 모드
    if [ $# -eq 0 ]; then
        print_section "Oracle SQL*Plus 접속 설정"
        echo "1. sys (sysdba) - 시스템 관리자"
        echo "2. system - 시스템 계정"
        echo "3. 일반 사용자 (.env 기본값 사용)"
        echo ""
        read_input "선택" "3" choice
        
        case "$choice" in
            1)
                username="sys"
                # 비밀번호는 기본값을 화면에 표시하지 않음
                read_input "비밀번호" "${NEW_SYS_PASSWORD:-${SYS_PASSWORD:-oracle}}" password "true"
                ;;
            2)
                username="system"
                read_input "비밀번호" "${NEW_SYSTEM_PASSWORD:-${SYSTEM_PASSWORD:-oracle}}" password "true"
                ;;
            3)
                # .env 기본값 사용 (APP_USER/APP_PASSWORD)
                read_input "사용자명" "$APP_USER" username
                read_input "비밀번호" "$APP_PASSWORD" password "true"
                ;;
            *)
                print_error "잘못된 선택입니다."
                return 1
                ;;
        esac
    elif [ $# -eq 1 ]; then
        # 사용자명만 제공된 경우
        username="$1"
        if [ "$username" = "sys" ]; then
            read_input "비밀번호" "${NEW_SYS_PASSWORD:-${SYS_PASSWORD:-oracle}}" password "true"
        elif [ "$username" = "system" ]; then
            read_input "비밀번호" "${NEW_SYSTEM_PASSWORD:-${SYSTEM_PASSWORD:-oracle}}" password "true"
        else
            read_input "비밀번호" "$APP_PASSWORD" password "true"
        fi
    fi
    
    # 접속 실행
    if [ -n "$username" ] && [ -n "$password" ]; then
        print_info "SQL*Plus에 ${username}으로 접속합니다..."
        if [ "$username" = "sys" ]; then
            exec_oracle_it ${CONTAINER_NAME} "sqlplus ${username}/${password}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba"
        else
            exec_oracle_it ${CONTAINER_NAME} "sqlplus ${username}/${password}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME}"
        fi
    else
        print_error "사용자명과 비밀번호를 모두 입력해야 합니다."
        return 1
    fi
}

# 컨테이너 shell 접속 (root 권한)
shell_access() {
    print_info "Oracle 컨테이너에 root 권한으로 접속 중..."
    docker exec -it -u root ${CONTAINER_NAME} bash
}

# 상세한 데이터베이스 상태 확인
show_database_status() {
    print_section "데이터베이스 상태 확인"
    
    # 프로세스 확인 (Oracle 11g XE는 xe_pmon_XE 패턴)
    if docker exec ${CONTAINER_NAME} pgrep -f "xe_pmon" > /dev/null; then
        print_success "Oracle 프로세스가 실행 중입니다"
        echo ""
        
        # 프로세스 수 확인
        PROC_COUNT=$(docker exec ${CONTAINER_NAME} pgrep -f "xe_" | wc -l)
        print_info "프로세스 수: ${PROC_COUNT}개"
        
        # 메모리 사용량
        MEM_USAGE=$(docker exec ${CONTAINER_NAME} ps aux | grep xe_ | grep -v grep | awk '{sum += $6} END {printf "%.2f", sum/1024}')
        print_info "메모리 사용량: ${MEM_USAGE} MB"
        
        # 리스너 상태
        if docker exec ${CONTAINER_NAME} bash -l -c "lsnrctl status" > /dev/null 2>&1; then
            print_info "리스너 상태: 실행중"
            
            # 포트 리스닝 확인
            if docker exec ${CONTAINER_NAME} netstat -tln 2>/dev/null | grep -q ":1521"; then
                print_info "포트 상태: 1521 리스닝"
            fi
        else
            print_warning "리스너 상태: 중지됨"
        fi
        
        # 데이터베이스 상태
        if docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"echo -e 'SELECT status FROM v\\$instance;\\nEXIT;' | sqlplus -s / as sysdba\"" 2>/dev/null | grep -q "OPEN"; then
            print_info "데이터베이스 상태: OPEN"
        else
            print_warning "데이터베이스 상태: MOUNTED 또는 CLOSED"
        fi
        
        # 활성 세션 수
        ACTIVE_SESSIONS=$(docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"echo -e 'SELECT COUNT(*) FROM V\\$SESSION WHERE STATUS = \\\'ACTIVE\\\';\\nEXIT;' | sqlplus -s / as sysdba\"" 2>/dev/null | grep -E '^[0-9]+$' | head -1)
        if [ -n "$ACTIVE_SESSIONS" ]; then
            print_info "활성 세션 수: ${ACTIVE_SESSIONS}개"
        fi
        
        # 테이블스페이스 사용률
        echo ""
        print_section "테이블스페이스 상태"
        docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"echo -e 'SELECT TABLESPACE_NAME, ROUND(USED_PERCENT, 1) AS USED_PCT FROM DBA_TABLESPACE_USAGE_METRICS ORDER BY USED_PERCENT DESC;\\nEXIT;' | sqlplus -s / as sysdba\"" 2>/dev/null | grep -E '^[A-Z]' | head -5
        
        echo ""
        print_section "로그 파일 위치"
        print_info "컨테이너 로그: docker logs ${CONTAINER_NAME}"
        print_info "Oracle 로그: /u01/app/oracle/diag/rdbms/xe/XE/trace/"
    else
        print_error "Oracle 프로세스가 실행되지 않습니다"
        echo ""
        print_info "데이터베이스를 시작하려면 '데이터베이스 관리' → '데이터베이스 시작'을 선택하세요."
    fi
}

# 파라미터 처리
case "$1" in
    --help|-h|help)
        echo -e "${GREEN}Oracle CLI 도구${NC}"
        echo ""
        echo "사용법: $0 [명령어] [옵션...]"
        echo ""
        echo -e "${BLUE}기본 명령어:${NC}"
        echo "  sql                - SQL*Plus 접속 (대화형)"
        echo "  sh                 - 컨테이너 쉘 접속 (root)"
        echo "  status             - 데이터베이스 상태 확인"
        echo "  start/stop/restart - 데이터베이스 제어"
        echo "  logs/ps/env        - 시스템 정보"
        echo "  sessions/tablespaces/memory/locks - Oracle 관리"
        echo "  exec [cmd]         - 명령어 실행"
        echo ""
        echo -e "${BLUE}예제:${NC}"
        echo "  $0 sql                        # .env 기본값으로 접속"
        echo "  $0 sql sys                    # sys/oracle로 접속"
        echo "  $0 sh                         # 컨테이너 쉘 접속"
        echo ""
        echo -e "${BLUE}대화형 모드:${NC}"
        echo "  $0                 # 대화형 메뉴 실행"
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
        exec_oracle ${CONTAINER_NAME} "sqlplus sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
STARTUP;
EXIT;
EOF"
        ;;
    
    stop)
        check_container "$CONTAINER_NAME"
        print_warning "데이터베이스를 중지합니다..."
        exec_oracle ${CONTAINER_NAME} "sqlplus sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
SHUTDOWN IMMEDIATE;
EXIT;
EOF"
        ;;
    
    restart)
        check_container "$CONTAINER_NAME"
        print_warning "데이터베이스를 재시작합니다..."
        exec_oracle ${CONTAINER_NAME} "sqlplus sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
SHUTDOWN IMMEDIATE;
STARTUP;
EXIT;
EOF"
        ;;
    
    logs)
        shift
        print_info "컨테이너 로그를 표시합니다..."
        docker logs "$@" ${CONTAINER_NAME}
        ;;
    
    ps)
        check_container "$CONTAINER_NAME"
        print_info "Oracle 프로세스 확인..."
        docker exec ${CONTAINER_NAME} ps aux | grep -E "(xe_|oracle)" | grep -v grep
        ;;
    
    env)
        check_container "$CONTAINER_NAME"
        print_info "Oracle 환경변수..."
        docker exec ${CONTAINER_NAME} env | grep -E '(ORACLE|NLS|PATH|LD_LIBRARY)' | sort
        ;;
    
    exec)
        check_container "$CONTAINER_NAME"
        shift
        if [ $# -eq 0 ]; then
            print_error "실행할 명령어를 지정하세요"
            exit 1
        fi
        print_info "명령어 실행: $*"
        exec_oracle_it ${CONTAINER_NAME} "$*"
        ;;
    
    sessions)
        check_container "$CONTAINER_NAME"
        print_info "활성 세션 목록..."
        docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
            echo \"SELECT SID, SERIAL#, USERNAME, STATUS, PROGRAM FROM V\\$SESSION WHERE STATUS = 'ACTIVE' AND USERNAME IS NOT NULL ORDER BY SID;\" | \
            sqlplus -s / as sysdba\""
        ;;
    
    tablespaces)
        check_container "$CONTAINER_NAME"
        print_info "테이블스페이스 상태..."
        docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
            echo 'SELECT TABLESPACE_NAME, ROUND(BYTES/(1024*1024),2) MB_SIZE, ROUND((BYTES-FREE_BYTES)/(1024*1024),2) MB_USED, ROUND(((BYTES-FREE_BYTES)/BYTES)*100,2) PCT_USED FROM (SELECT TABLESPACE_NAME, SUM(BYTES) BYTES FROM DBA_DATA_FILES GROUP BY TABLESPACE_NAME) DF LEFT JOIN (SELECT TABLESPACE_NAME, SUM(BYTES) BYTES FROM DBA_FREE_SPACE GROUP BY TABLESPACE_NAME) FS ON DF.TABLESPACE_NAME = FS.TABLESPACE_NAME) ORDER BY PCT_USED DESC;' | \
            sqlplus -s / as sysdba\""
        ;;
    
    memory)
        check_container "$CONTAINER_NAME"
        print_info "메모리 사용 현황..."
        echo ""
        print_section "SGA 정보"
        docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
            echo 'SELECT NAME, VALUE/(1024*1024) MB FROM V\$SGA ORDER BY VALUE DESC;' | \
            sqlplus -s / as sysdba\"" 2>/dev/null
        echo ""
        print_section "프로세스 메모리"
        docker exec ${CONTAINER_NAME} ps aux | grep xe_ | grep -v grep | awk '{sum += $6} END {printf "총 메모리 사용량: %.2f MB\n", sum/1024}' 2>/dev/null || echo "메모리 정보를 가져올 수 없습니다."
        ;;
    
    locks)
        check_container "$CONTAINER_NAME"
        print_info "테이블 락 확인..."
        docker exec ${CONTAINER_NAME} bash -l -c "su - oracle -c \"
            echo 'SELECT S.SID, S.SERIAL#, S.USERNAME, O.OBJECT_NAME, L.LOCKED_MODE FROM V\$LOCKED_OBJECT L, V\$SESSION S, DBA_OBJECTS O WHERE L.SESSION_ID = S.SID AND L.OBJECT_ID = O.OBJECT_ID ORDER BY S.SID;' | \
            sqlplus -s / as sysdba\""
        ;;

    "")
        # 대화형 모드
        show_interactive_menu
        ;;
    
    *)
        print_error "알 수 없는 명령어: $1"
        echo ""
        echo -e "${GREEN}Oracle CLI 도구${NC}"
        echo ""
        echo "사용법: $0 [명령어] [옵션...]"
        echo ""
        echo "대화형 모드로 실행하려면: $0"
        echo "도움말을 보려면: $0 --help"
        exit 1
        ;;
esac