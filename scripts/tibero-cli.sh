#!/bin/bash
# Tibero CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 컨테이너 이름
CONTAINER_NAME="dev-tibero"

# 도움말 표시
show_help() {
    echo -e "${GREEN}Tibero CLI 도구${NC}"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    echo "명령어:"
    echo "  shell, sh        - Tibero 컨테이너에 접속 (tibero 사용자)"
    echo "  root             - Tibero 컨테이너에 root로 접속"
    echo "  sql [user/pass]  - tbsql 실행 (기본: sys/tibero)"
    echo "  status           - 데이터베이스 상태 확인"
    echo "  start            - 데이터베이스 시작 (tbboot)"
    echo "  stop             - 데이터베이스 중지 (tbdown)"
    echo "  restart          - 데이터베이스 재시작"
    echo "  logs             - 컨테이너 로그 보기"
    echo "  ps               - Tibero 프로세스 확인"
    echo "  env              - 환경변수 확인"
    echo "  exec <cmd>       - 임의의 명령어 실행 (tibero 사용자)"
    echo ""
    echo "예제:"
    echo "  $0 sql                     # sys 계정으로 SQL 접속"
    echo "  $0 sql devuser/dev123!     # 특정 사용자로 SQL 접속"
    echo "  $0 exec tbstat             # tbstat 명령 실행"
    echo "  $0 logs -f                 # 실시간 로그 보기"
}

# 컨테이너 실행 확인
check_container() {
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
        echo "컨테이너를 먼저 시작하세요:"
        echo "  ./scripts/start-db.sh tibero"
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