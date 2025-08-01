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
else
    echo -e "${RED}오류: .env 파일을 찾을 수 없습니다.${NC}"
    exit 1
fi

# 도움말 표시
show_help() {
    echo -e "${GREEN}Oracle CLI 도구${NC}"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    echo -e "${BLUE}기본 명령어:${NC}"
    echo "  sql [user] [pass] [db]  - SQL*Plus 접속 (기본: sys as sysdba)"
    echo "  exec [cmd]              - 컨테이너에서 명령 실행"
    echo "  logs                    - 컨테이너 로그 보기"
    echo "  status                  - 데이터베이스 상태 확인"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0 sql                        # SYS로 접속"
    echo "  $0 sql system                 # SYSTEM으로 접속"
    echo "  $0 sql devuser dev123! DEVPDB # PDB에 사용자로 접속"
    echo ""
    echo -e "${BLUE}백업/복원:${NC}"
    echo "  ./scripts/backup.sh           # 백업 실행"
    echo "  ./scripts/restore.sh          # 복원 실행"
}

# SQL*Plus 접속
sql_connect() {
    local username="${1}"
    local password="${2}"
    local connect_string="${3}"
    
    # 파라미터 없으면 SYS로 접속
    if [ -z "$username" ]; then
        echo -e "${BLUE}Oracle에 SYS로 접속 중...${NC}"
        docker exec -it ${CONTAINER_NAME} sqlplus sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba
        return
    fi
    
    # SYS 사용자 처리
    if [ "${username,,}" = "sys" ]; then
        echo -e "${BLUE}Oracle에 SYS로 접속 중...${NC}"
        docker exec -it ${CONTAINER_NAME} sqlplus sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba
        return
    fi
    
    # SYSTEM 사용자 처리
    if [ "${username,,}" = "system" ] && [ -z "$password" ]; then
        password="${SYSTEM_PASSWORD}"
    fi
    
    # 비밀번호가 없으면 입력 받기
    if [ -z "$password" ]; then
        echo -e "${YELLOW}사용자 $username의 비밀번호를 입력하세요:${NC}"
        read -s password
        echo ""
    fi
    
    # 연결 문자열 구성
    if [ -z "$connect_string" ]; then
        connect_string="localhost:1521/XE"
    else
        # PDB 이름만 제공된 경우
        if [[ ! "$connect_string" =~ [:/@] ]]; then
            connect_string="localhost:1521/${connect_string}"
        fi
    fi
    
    echo -e "${BLUE}Oracle에 ${username}으로 접속 중...${NC}"
    docker exec -it ${CONTAINER_NAME} sqlplus ${username}/${password}@${connect_string}
}

# 컨테이너에서 명령 실행
exec_command() {
    docker exec -it ${CONTAINER_NAME} "$@"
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
        docker exec ${CONTAINER_NAME} bash -c "
        echo 'SELECT BANNER FROM V\$VERSION;' | sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba
        echo ''
        echo 'SHOW PDBS' | sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba | grep -E 'PDB|---'
        echo ''
        echo 'SELECT USERNAME, ACCOUNT_STATUS FROM DBA_USERS WHERE USERNAME NOT IN (SELECT USERNAME FROM DBA_USERS WHERE ORACLE_MAINTAINED = 'Y') ORDER BY USERNAME;' | sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba
        " 2>/dev/null || echo -e "${YELLOW}데이터베이스가 아직 준비 중입니다...${NC}"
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
    exec)
        check_container
        shift
        exec_command "$@"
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