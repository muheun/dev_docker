#!/bin/bash

# Redis CLI 도구
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo "오류: .env 파일을 찾을 수 없습니다."
    exit 1
fi

# 함수 정의
show_help() {
    echo "사용법: $0 [명령]"
    echo ""
    echo "명령어:"
    echo "  cli           Redis CLI 접속"
    echo "  exec [cmd]    컨테이너에서 명령 실행"
    echo "  logs          로그 보기"
    echo "  status        Redis 상태 확인"
    echo "  info          Redis 정보 표시"
    echo "  monitor       Redis 명령 모니터링"
    echo "  stats         메모리 통계 표시"
    echo "  flush         모든 데이터 삭제 (주의!)"
    echo "  help          이 도움말 표시"
}

# Redis CLI 접속
redis_cli() {
    echo "Redis CLI 접속 중..."
    docker exec -it ${CONTAINER_NAME} redis-cli -a ${PASSWORD}
}

# 컨테이너에서 명령 실행
exec_command() {
    docker exec -it ${CONTAINER_NAME} "$@"
}

# 로그 보기
show_logs() {
    docker logs -f ${CONTAINER_NAME}
}

# 상태 확인
check_status() {
    echo "=== 컨테이너 상태 ==="
    docker ps --filter "name=${CONTAINER_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
    
    echo -e "\n=== Redis 상태 ==="
    docker exec ${CONTAINER_NAME} redis-cli -a ${PASSWORD} --no-auth-warning ping
    
    echo -e "\n=== 연결된 클라이언트 ==="
    docker exec ${CONTAINER_NAME} redis-cli -a ${PASSWORD} --no-auth-warning client list
}

# Redis 정보
redis_info() {
    docker exec ${CONTAINER_NAME} redis-cli -a ${PASSWORD} --no-auth-warning info
}

# Redis 모니터링
redis_monitor() {
    echo "Redis 명령 모니터링 중... (Ctrl+C로 종료)"
    docker exec -it ${CONTAINER_NAME} redis-cli -a ${PASSWORD} --no-auth-warning monitor
}

# 메모리 통계
memory_stats() {
    echo "=== 메모리 사용량 ==="
    docker exec ${CONTAINER_NAME} redis-cli -a ${PASSWORD} --no-auth-warning info memory | grep -E "used_memory|used_memory_human|used_memory_peak_human|maxmemory|maxmemory_human"
    
    echo -e "\n=== 키 통계 ==="
    docker exec ${CONTAINER_NAME} redis-cli -a ${PASSWORD} --no-auth-warning info keyspace
}

# 모든 데이터 삭제
flush_all() {
    echo "경고: 모든 Redis 데이터가 삭제됩니다!"
    read -p "정말로 계속하시겠습니까? (yes/no) " -r
    if [[ $REPLY == "yes" ]]; then
        docker exec ${CONTAINER_NAME} redis-cli -a ${PASSWORD} --no-auth-warning flushall
        echo "모든 데이터가 삭제되었습니다."
    else
        echo "취소되었습니다."
    fi
}

# 메인 처리
case "$1" in
    cli)
        redis_cli
        ;;
    exec)
        shift
        exec_command "$@"
        ;;
    logs)
        show_logs
        ;;
    status)
        check_status
        ;;
    info)
        redis_info
        ;;
    monitor)
        redis_monitor
        ;;
    stats)
        memory_stats
        ;;
    flush)
        flush_all
        ;;
    --help|-h|"")
        show_help
        ;;
    *)
        echo "알 수 없는 명령: $1"
        show_help
        exit 1
        ;;
esac