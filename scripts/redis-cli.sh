#!/bin/bash
# Redis CLI 헬퍼 스크립트 - 컨테이너 내부 명령어 실행을 쉽게 도와줍니다

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# .env 파일 로드 (존재하는 경우)
ENV_FILE="$(dirname "$0")/../.env"
if [ -f "$ENV_FILE" ]; then
    # .env 파일에서 REDIS1_ 로 시작하는 변수 로드 (REDIS1_SAVE 제외)
    export $(grep -E '^REDIS1_' "$ENV_FILE" | grep -v REDIS1_SAVE | xargs)
    # REDIS1_SAVE는 공백이 포함되어 있으므로 따로 처리
    eval $(grep '^REDIS1_SAVE=' "$ENV_FILE")
fi

# 컨테이너 이름
CONTAINER_NAME="${REDIS1_CONTAINER_NAME:-dev-redis1}"

# Redis 환경변수 설정 (기본값 포함)
REDIS_PASSWORD="${REDIS1_PASSWORD:-redis123!}"
REDIS_PORT="${REDIS1_PORT:-16379}"
REDIS_SAVE="${REDIS1_SAVE:-900 1 300 10 60 10000}"
REDIS_DATABASES="${REDIS1_DATABASES:-16}"
REDIS_MAXMEMORY="${REDIS1_MAXMEMORY:-256mb}"
REDIS_MAXMEMORY_POLICY="${REDIS1_MAXMEMORY_POLICY:-allkeys-lru}"
REDIS_MAXCLIENTS="${REDIS1_MAXCLIENTS:-1000}"
REDIS_TIMEOUT="${REDIS1_TIMEOUT:-300}"
REDIS_TCP_KEEPALIVE="${REDIS1_TCP_KEEPALIVE:-60}"
REDIS_LOGLEVEL="${REDIS1_LOGLEVEL:-notice}"
REDIS_SLOWLOG_LOG_SLOWER_THAN="${REDIS1_SLOWLOG_LOG_SLOWER_THAN:-10000}"
REDIS_SLOWLOG_MAX_LEN="${REDIS1_SLOWLOG_MAX_LEN:-128}"

# 도움말 표시
show_help() {
    echo -e "${GREEN}Redis CLI 도구${NC}"
    echo ""
    echo "사용법: $0 <명령어> [옵션...]"
    echo ""
    echo "명령어:"
    echo "  shell, sh        - Redis 컨테이너에 접속"
    echo "  root             - Redis 컨테이너에 root로 접속"
    echo "  cli [db]         - redis-cli 실행 (기본: DB 0)"
    echo "  status           - Redis 서버 상태 확인"
    echo "  logs             - 컨테이너 로그 보기"
    echo "  ps               - Redis 프로세스 확인"
    echo "  exec <cmd>       - 임의의 명령어 실행"
    echo ""
    echo -e "${BLUE}모니터링/분석 명령어:${NC}"
    echo "  info [section]   - Redis 정보 보기 (server/clients/memory/stats 등)"
    echo "  monitor          - 실시간 명령어 모니터링"
    echo "  slowlog          - 슬로우 로그 확인"
    echo "  bigkeys          - 큰 키 분석"
    echo "  latency          - 지연 시간 분석"
    echo ""
    echo "예제:"
    echo "  $0 cli                     # redis-cli 실행 (DB 0)"
    echo "  $0 cli 1                   # redis-cli 실행 (DB 1)"
    echo "  $0 info memory             # 메모리 정보 보기"
    echo "  $0 monitor                 # 실시간 명령어 모니터링"
    echo "  $0 bigkeys                 # 큰 키 분석"
}

# 컨테이너 실행 확인
check_container() {
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
        echo "컨테이너를 먼저 시작하세요:"
        echo "  ./scripts/start.sh redis"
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
        echo -e "${BLUE}Redis 컨테이너에 접속합니다...${NC}"
        docker exec -it ${CONTAINER_NAME} bash
        ;;
    
    root)
        check_container
        echo -e "${YELLOW}Root 권한으로 컨테이너에 접속합니다...${NC}"
        docker exec -it -u root ${CONTAINER_NAME} bash
        ;;
    
    cli)
        check_container
        DB_NUM="${2:-0}"
        
        if [ -n "$REDIS_PASSWORD" ]; then
            echo -e "${BLUE}redis-cli에 접속합니다 (DB ${DB_NUM})...${NC}"
            docker exec -it ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" -n ${DB_NUM}
        else
            echo -e "${BLUE}redis-cli에 접속합니다 (DB ${DB_NUM})...${NC}"
            docker exec -it ${CONTAINER_NAME} redis-cli -n ${DB_NUM}
        fi
        ;;
    
    status)
        check_container
        echo -e "${GREEN}Redis 상태 확인...${NC}"
        echo ""
        
        # Redis 서버 정보
        if [ -n "$REDIS_PASSWORD" ]; then
            SERVER_INFO=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" INFO server 2>/dev/null)
        else
            SERVER_INFO=$(docker exec ${CONTAINER_NAME} redis-cli INFO server 2>/dev/null)
        fi
        
        if [ -n "$SERVER_INFO" ]; then
            echo -e "${GREEN}✓ Redis가 실행 중입니다${NC}"
            
            # 버전 정보
            VERSION=$(echo "$SERVER_INFO" | grep "redis_version:" | cut -d: -f2 | tr -d '\r')
            echo -e "${BLUE}버전${NC}: $VERSION"
            
            # 프로세스 ID
            PID=$(echo "$SERVER_INFO" | grep "process_id:" | cut -d: -f2 | tr -d '\r')
            echo -e "${BLUE}프로세스 ID${NC}: $PID"
            
            # 업타임
            UPTIME=$(echo "$SERVER_INFO" | grep "uptime_in_seconds:" | cut -d: -f2 | tr -d '\r')
            UPTIME_DAYS=$(echo "$SERVER_INFO" | grep "uptime_in_days:" | cut -d: -f2 | tr -d '\r')
            echo -e "${BLUE}업타임${NC}: ${UPTIME_DAYS}일 (${UPTIME}초)"
            
            # 메모리 정보
            echo ""
            if [ -n "$REDIS_PASSWORD" ]; then
                MEMORY_INFO=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" INFO memory 2>/dev/null)
            else
                MEMORY_INFO=$(docker exec ${CONTAINER_NAME} redis-cli INFO memory 2>/dev/null)
            fi
            
            USED_MEMORY=$(echo "$MEMORY_INFO" | grep "used_memory_human:" | cut -d: -f2 | tr -d '\r')
            USED_MEMORY_RSS=$(echo "$MEMORY_INFO" | grep "used_memory_rss_human:" | cut -d: -f2 | tr -d '\r')
            echo -e "${BLUE}메모리 사용량${NC}: $USED_MEMORY (RSS: $USED_MEMORY_RSS)"
            
            # 연결 정보
            if [ -n "$REDIS_PASSWORD" ]; then
                CLIENTS_INFO=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" INFO clients 2>/dev/null)
            else
                CLIENTS_INFO=$(docker exec ${CONTAINER_NAME} redis-cli INFO clients 2>/dev/null)
            fi
            
            CONNECTED_CLIENTS=$(echo "$CLIENTS_INFO" | grep "connected_clients:" | cut -d: -f2 | tr -d '\r')
            echo -e "${BLUE}연결된 클라이언트${NC}: $CONNECTED_CLIENTS"
            
            # 키 통계
            if [ -n "$REDIS_PASSWORD" ]; then
                KEYSPACE_INFO=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" INFO keyspace 2>/dev/null)
            else
                KEYSPACE_INFO=$(docker exec ${CONTAINER_NAME} redis-cli INFO keyspace 2>/dev/null)
            fi
            
            echo ""
            echo -e "${BLUE}데이터베이스별 키 수${NC}:"
            echo "$KEYSPACE_INFO" | grep "^db" | while read line; do
                DB=$(echo "$line" | cut -d: -f1)
                KEYS=$(echo "$line" | cut -d: -f2 | cut -d, -f1 | cut -d= -f2)
                echo "  $DB: $KEYS 개"
            done
            
            # 포트 상태
            if docker exec ${CONTAINER_NAME} netstat -tln 2>/dev/null | grep -q ":6379"; then
                echo ""
                echo -e "${BLUE}포트 상태${NC}: ${GREEN}6379 리스닝${NC}"
            fi
            
            # 설정 정보
            echo ""
            echo -e "${BLUE}주요 설정${NC}:"
            
            # maxmemory 확인
            if [ -n "$REDIS_PASSWORD" ]; then
                MAXMEMORY=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" CONFIG GET maxmemory 2>/dev/null | tail -1)
                MAXMEMORY_POLICY=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" CONFIG GET maxmemory-policy 2>/dev/null | tail -1)
                MAXCLIENTS=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" CONFIG GET maxclients 2>/dev/null | tail -1)
                TIMEOUT=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" CONFIG GET timeout 2>/dev/null | tail -1)
                TCP_KEEPALIVE=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" CONFIG GET tcp-keepalive 2>/dev/null | tail -1)
                LOGLEVEL=$(docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" CONFIG GET loglevel 2>/dev/null | tail -1)
            else
                MAXMEMORY=$(docker exec ${CONTAINER_NAME} redis-cli CONFIG GET maxmemory 2>/dev/null | tail -1)
                MAXMEMORY_POLICY=$(docker exec ${CONTAINER_NAME} redis-cli CONFIG GET maxmemory-policy 2>/dev/null | tail -1)
                MAXCLIENTS=$(docker exec ${CONTAINER_NAME} redis-cli CONFIG GET maxclients 2>/dev/null | tail -1)
                TIMEOUT=$(docker exec ${CONTAINER_NAME} redis-cli CONFIG GET timeout 2>/dev/null | tail -1)
                TCP_KEEPALIVE=$(docker exec ${CONTAINER_NAME} redis-cli CONFIG GET tcp-keepalive 2>/dev/null | tail -1)
                LOGLEVEL=$(docker exec ${CONTAINER_NAME} redis-cli CONFIG GET loglevel 2>/dev/null | tail -1)
            fi
            
            if [ "$MAXMEMORY" = "0" ]; then
                echo "  최대 메모리: 무제한"
            else
                MAXMEMORY_HUMAN=$(echo "$MAXMEMORY" | awk '{
                    if ($1 >= 1073741824) printf "%.1fGB", $1/1073741824
                    else if ($1 >= 1048576) printf "%.1fMB", $1/1048576
                    else if ($1 >= 1024) printf "%.1fKB", $1/1024
                    else printf "%dB", $1
                }')
                echo "  최대 메모리: $MAXMEMORY_HUMAN"
            fi
            echo "  메모리 정책: $MAXMEMORY_POLICY"
            echo "  최대 클라이언트: $MAXCLIENTS"
            echo "  유휴 타임아웃: ${TIMEOUT}초"
            echo "  TCP Keepalive: ${TCP_KEEPALIVE}초"
            echo "  로그 레벨: $LOGLEVEL"
        else
            echo -e "${RED}✗ Redis에 연결할 수 없습니다${NC}"
        fi
        ;;
    
    logs)
        shift
        echo -e "${BLUE}컨테이너 로그를 표시합니다...${NC}"
        docker logs "$@" ${CONTAINER_NAME}
        ;;
    
    ps)
        check_container
        echo -e "${GREEN}Redis 프로세스 확인...${NC}"
        docker exec ${CONTAINER_NAME} ps aux | grep redis-server | grep -v grep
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
    
    info)
        check_container
        SECTION="${2:-}"
        
        echo -e "${GREEN}Redis 정보${NC}"
        if [ -n "$SECTION" ]; then
            echo "섹션: $SECTION"
        fi
        echo ""
        
        if [ -n "$REDIS_PASSWORD" ]; then
            docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" INFO $SECTION 2>/dev/null
        else
            docker exec ${CONTAINER_NAME} redis-cli INFO $SECTION 2>/dev/null
        fi
        ;;
    
    monitor)
        check_container
        echo -e "${YELLOW}Redis 명령어 모니터링을 시작합니다... (Ctrl+C로 종료)${NC}"
        echo ""
        
        if [ -n "$REDIS_PASSWORD" ]; then
            docker exec -it ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" MONITOR
        else
            docker exec -it ${CONTAINER_NAME} redis-cli MONITOR
        fi
        ;;
    
    slowlog)
        check_container
        echo -e "${GREEN}슬로우 로그 (최근 10개)${NC}"
        echo ""
        
        if [ -n "$REDIS_PASSWORD" ]; then
            docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" SLOWLOG GET 10
        else
            docker exec ${CONTAINER_NAME} redis-cli SLOWLOG GET 10
        fi
        ;;
    
    bigkeys)
        check_container
        echo -e "${GREEN}큰 키 분석 중...${NC}"
        echo -e "${YELLOW}주의: 이 작업은 서버 부하를 유발할 수 있습니다${NC}"
        echo ""
        
        if [ -n "$REDIS_PASSWORD" ]; then
            docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" --bigkeys
        else
            docker exec ${CONTAINER_NAME} redis-cli --bigkeys
        fi
        ;;
    
    latency)
        check_container
        echo -e "${GREEN}지연 시간 분석${NC}"
        echo ""
        
        if [ -n "$REDIS_PASSWORD" ]; then
            echo "최근 지연 이벤트:"
            docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" LATENCY LATEST
            echo ""
            echo "지연 히스토리:"
            docker exec ${CONTAINER_NAME} redis-cli -a "${REDIS_PASSWORD}" LATENCY HISTORY command
        else
            echo "최근 지연 이벤트:"
            docker exec ${CONTAINER_NAME} redis-cli LATENCY LATEST
            echo ""
            echo "지연 히스토리:"
            docker exec ${CONTAINER_NAME} redis-cli LATENCY HISTORY command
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