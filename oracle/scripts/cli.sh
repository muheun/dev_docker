#!/bin/bash
# Oracle CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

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
CONTAINER_NAME="${CONTAINER_NAME:-dev-oracle1}"

# Oracle 환경변수는 Dockerfile에서 영구 설정되어 있음
# Oracle 명령어 실행을 위한 헬퍼 함수
exec_oracle() {
    docker exec ${1} bash -l -c "${2}"
}

exec_oracle_it() {
    docker exec -it ${1} bash -l -c "${2}"
}

# 도움말 표시
show_help() {
    echo -e "${GREEN}Oracle CLI 도구${NC}"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    echo -e "${BLUE}기본 명령어:${NC}"
    echo "  sql [user] [pass]  - SQL*Plus 실행 (기본: system)"
    echo "  shell              - 컨테이너 bash 쉘 접속"
    echo "  root               - root 권한으로 컨테이너 접속"
    echo "  status             - 데이터베이스 상태 확인"
    echo "  start/stop         - 데이터베이스 시작/중지"
    echo "  restart            - 데이터베이스 재시작"
    echo "  logs               - 컨테이너 로그 보기"
    echo "  ps                 - Oracle 프로세스 확인"
    echo "  env                - Oracle 환경변수 확인"
    echo "  exec [cmd]         - Oracle 사용자로 명령 실행"
    echo ""
    echo -e "${BLUE}추가 명령어:${NC}"
    echo "  sessions           - 활성 세션 목록 보기"
    echo "  tablespaces        - 테이블스페이스 상태 확인"
    echo "  memory             - 메모리 사용 현황 확인"
    echo "  locks              - 테이블 락 확인"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0 sql                        # sys로 SQL 접속"
    echo "  $0 sql system                 # system으로 접속"
    echo "  $0 sql devuser dev123!        # 특정 사용자로 접속"
    echo "  $0 exec 'lsnrctl status'      # Oracle 명령 실행"
    echo ""
    echo -e "${BLUE}백업/복원:${NC}"
    echo "  ./scripts/backup.sh           # 백업 실행"
    echo "  ./scripts/restore.sh          # 복원 실행"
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

# 명령어 처리
case "$1" in
    --help|-h|help)
        show_help
        ;;
    
    shell|sh)
        check_container
        echo -e "${BLUE}Oracle 컨테이너에 접속합니다...${NC}"
        docker exec -it ${CONTAINER_NAME} bash
        ;;
    
    root)
        check_container
        echo -e "${YELLOW}Root 권한으로 컨테이너에 접속합니다...${NC}"
        docker exec -it ${CONTAINER_NAME} bash
        ;;
    
    sql)
        check_container
        USER="${2}"
        PASS="${3}"
        
        if [ -z "$USER" ]; then
            # 사용자 지정 없으면 system으로 접속 (기본)
            echo -e "${BLUE}SQL*Plus에 system으로 접속합니다...${NC}"
            exec_oracle_it ${CONTAINER_NAME} "sqlplus system/oracle@localhost:1521/XE"
        elif [ "$USER" = "sys" ] && [ -z "$PASS" ]; then
            # sys 사용자
            echo -e "${BLUE}SQL*Plus에 sys로 접속합니다...${NC}"
            exec_oracle_it ${CONTAINER_NAME} "sqlplus sys/oracle@localhost:1521/XE as sysdba"
        elif [ -n "$PASS" ]; then
            # 사용자와 비밀번호 모두 제공된 경우
            echo -e "${BLUE}SQL*Plus에 ${USER}로 접속합니다...${NC}"
            if [ "$USER" = "sys" ]; then
                exec_oracle_it ${CONTAINER_NAME} "sqlplus ${USER}/${PASS}@localhost:1521/XE as sysdba"
            else
                exec_oracle_it ${CONTAINER_NAME} "sqlplus ${USER}/${PASS}@localhost:1521/XE"
            fi
        else
            # 사용자만 제공된 경우
            echo -e "${BLUE}SQL*Plus에 ${USER}로 접속합니다 (비밀번호 입력 필요)...${NC}"
            if [ "$USER" = "sys" ]; then
                exec_oracle_it ${CONTAINER_NAME} "sqlplus ${USER}@localhost:1521/XE as sysdba"
            else
                exec_oracle_it ${CONTAINER_NAME} "sqlplus ${USER}@localhost:1521/XE"
            fi
        fi
        ;;
    
    status)
        check_container
        echo -e "${GREEN}데이터베이스 상태 확인...${NC}"
        echo ""
        
        # 프로세스 확인 (Oracle 11g XE는 xe_pmon_XE 패턴)
        if docker exec ${CONTAINER_NAME} pgrep -f "xe_pmon" > /dev/null; then
            echo -e "${GREEN}✓ Oracle 프로세스가 실행 중입니다${NC}"
            echo ""
            
            # 프로세스 수 확인
            PROC_COUNT=$(docker exec ${CONTAINER_NAME} pgrep -f "xe_" | wc -l)
            echo -e "${BLUE}프로세스 수${NC}: ${PROC_COUNT}개"
            
            # 메모리 사용량
            MEM_USAGE=$(docker exec ${CONTAINER_NAME} ps aux | grep xe_ | grep -v grep | awk '{sum += $6} END {printf "%.2f", sum/1024}')
            echo -e "${BLUE}메모리 사용량${NC}: ${MEM_USAGE} MB"
            
            # 리스너 상태
            if docker exec ${CONTAINER_NAME} bash -l -c "lsnrctl status" > /dev/null 2>&1; then
                echo -e "${BLUE}리스너 상태${NC}: ${GREEN}실행중${NC}"
                
                # 포트 리스닝 확인
                if docker exec ${CONTAINER_NAME} netstat -tln 2>/dev/null | grep -q ":1521"; then
                    echo -e "${BLUE}포트 상태${NC}: ${GREEN}1521 리스닝${NC}"
                fi
            else
                echo -e "${BLUE}리스너 상태${NC}: ${RED}중지됨${NC}"
            fi
            
            # 데이터베이스 상태
            if docker exec ${CONTAINER_NAME} bash -l -c "echo -e 'SELECT status FROM v\$instance;\nEXIT;' | sqlplus -s sys/oracle@localhost:1521/XE as sysdba" 2>/dev/null | grep -q "OPEN"; then
                echo -e "${BLUE}데이터베이스 상태${NC}: ${GREEN}OPEN${NC}"
            else
                echo -e "${BLUE}데이터베이스 상태${NC}: ${YELLOW}MOUNTED 또는 CLOSED${NC}"
            fi
            
            # 로그 파일 위치 안내
            
            # 활성 세션 수
            ACTIVE_SESSIONS=$(docker exec ${CONTAINER_NAME} bash -l -c "echo -e 'SELECT COUNT(*) FROM V\$SESSION WHERE STATUS = \'ACTIVE\';\nEXIT;' | sqlplus -s sys/oracle@localhost:1521/XE as sysdba" 2>/dev/null | grep -E '^[0-9]+$' | head -1)
            if [ -n "$ACTIVE_SESSIONS" ]; then
                echo -e "${BLUE}활성 세션 수${NC}: ${ACTIVE_SESSIONS}개"
            fi
            
            # 테이블스페이스 사용률
            echo ""
            echo -e "${BLUE}테이블스페이스 상태${NC}:"
            docker exec ${CONTAINER_NAME} bash -l -c "echo -e 'SELECT TABLESPACE_NAME, ROUND(USED_PERCENT, 1) AS USED_PCT FROM DBA_TABLESPACE_USAGE_METRICS ORDER BY USED_PERCENT DESC;\nEXIT;' | sqlplus -s sys/oracle@localhost:1521/XE as sysdba" 2>/dev/null | grep -E '^[A-Z]' | head -5
            
            echo ""
            echo -e "${BLUE}로그 파일 위치${NC}:"
            echo "  컨테이너 로그: docker logs ${CONTAINER_NAME}"
            echo "  Oracle 로그: /u01/app/oracle/diag/rdbms/xe/XE/trace/"
        else
            echo -e "${RED}✗ Oracle 프로세스가 실행되지 않습니다${NC}"
            echo ""
            echo "데이터베이스를 시작하려면: $0 start"
        fi
        ;;
    
    start)
        check_container
        echo -e "${GREEN}데이터베이스를 시작합니다...${NC}"
        exec_oracle ${CONTAINER_NAME} "sqlplus sys/oracle@localhost:1521/XE as sysdba <<EOF
STARTUP;
EXIT;
EOF"
        ;;
    
    stop)
        check_container
        echo -e "${YELLOW}데이터베이스를 중지합니다...${NC}"
        exec_oracle ${CONTAINER_NAME} "sqlplus sys/oracle@localhost:1521/XE as sysdba <<EOF
SHUTDOWN IMMEDIATE;
EXIT;
EOF"
        ;;
    
    restart)
        check_container
        echo -e "${YELLOW}데이터베이스를 재시작합니다...${NC}"
        exec_oracle ${CONTAINER_NAME} "sqlplus sys/oracle@localhost:1521/XE as sysdba <<EOF
SHUTDOWN IMMEDIATE;
STARTUP;
EXIT;
EOF"
        ;;
    
    logs)
        shift
        echo -e "${BLUE}컨테이너 로그를 표시합니다...${NC}"
        docker logs "$@" ${CONTAINER_NAME}
        ;;
    
    ps)
        check_container
        echo -e "${GREEN}Oracle 프로세스 확인...${NC}"
        docker exec ${CONTAINER_NAME} ps aux | grep -E "(xe_|oracle)" | grep -v grep
        ;;
    
    env)
        check_container
        echo -e "${GREEN}Oracle 환경변수...${NC}"
        docker exec ${CONTAINER_NAME} env | grep -E '(ORACLE|NLS|PATH|LD_LIBRARY)' | sort
        ;;
    
    exec)
        check_container
        shift
        if [ $# -eq 0 ]; then
            echo -e "${RED}오류: 실행할 명령어를 지정하세요${NC}"
            exit 1
        fi
        exec_oracle_it ${CONTAINER_NAME} "$*"
        ;;
    
    sessions)
        check_container
        echo -e "${GREEN}활성 세션 목록...${NC}"
        docker exec ${CONTAINER_NAME} bash -l -c "
            echo \"SELECT SID, SERIAL#, USERNAME, STATUS, PROGRAM FROM V\\\$SESSION WHERE STATUS = 'ACTIVE' AND USERNAME IS NOT NULL ORDER BY SID;\" | \
            sqlplus -s sys/oracle@localhost:1521/XE as sysdba"
        ;;
    
    tablespaces)
        check_container
        echo -e "${GREEN}테이블스페이스 상태...${NC}"
        docker exec ${CONTAINER_NAME} bash -l -c "
            echo 'SELECT TABLESPACE_NAME, ROUND(BYTES/(1024*1024),2) MB_SIZE, ROUND((BYTES-FREE_BYTES)/(1024*1024),2) MB_USED, ROUND(((BYTES-FREE_BYTES)/BYTES)*100,2) PCT_USED FROM (SELECT DF.TABLESPACE_NAME, DF.BYTES, NVL(FS.BYTES,0) FREE_BYTES FROM (SELECT TABLESPACE_NAME, SUM(BYTES) BYTES FROM DBA_DATA_FILES GROUP BY TABLESPACE_NAME) DF LEFT JOIN (SELECT TABLESPACE_NAME, SUM(BYTES) BYTES FROM DBA_FREE_SPACE GROUP BY TABLESPACE_NAME) FS ON DF.TABLESPACE_NAME = FS.TABLESPACE_NAME) ORDER BY PCT_USED DESC;' | \
            sqlplus -s sys/oracle@localhost:1521/XE as sysdba"
        ;;
    
    memory)
        check_container
        echo -e "${GREEN}메모리 사용 현황...${NC}"
        echo ""
        echo -e "${BLUE}SGA 정보:${NC}"
        # Oracle 11g XE에서는 V$SGA_DYNAMIC_COMPONENTS 대신 V$SGA 사용
        docker exec ${CONTAINER_NAME} bash -l -c "
            echo 'SELECT NAME, VALUE/(1024*1024) MB FROM V\$SGA ORDER BY VALUE DESC;' | \
            sqlplus -s sys/oracle@localhost:1521/XE as sysdba" 2>/dev/null
        echo ""
        echo -e "${BLUE}프로세스 메모리:${NC}"
        docker exec ${CONTAINER_NAME} ps aux | grep xe_ | grep -v grep | awk '{sum += $6} END {printf "총 메모리 사용량: %.2f MB\n", sum/1024}' 2>/dev/null || echo "메모리 정보를 가져올 수 없습니다."
        ;;
    
    locks)
        check_container
        echo -e "${GREEN}테이블 락 확인...${NC}"
        docker exec ${CONTAINER_NAME} bash -l -c "
            echo 'SELECT S.SID, S.SERIAL#, S.USERNAME, O.OBJECT_NAME, L.LOCKED_MODE FROM V\$LOCKED_OBJECT L, V\$SESSION S, DBA_OBJECTS O WHERE L.SESSION_ID = S.SID AND L.OBJECT_ID = O.OBJECT_ID ORDER BY S.SID;' | \
            sqlplus -s sys/oracle@localhost:1521/XE as sysdba"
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