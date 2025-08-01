#!/bin/bash

# PostgreSQL CLI 도구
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
    echo "  sql           PostgreSQL SQL 프롬프트 접속"
    echo "  postgres-sql  postgres 계정으로 SQL 프롬프트 접속"
    echo "  exec [cmd]    컨테이너에서 명령 실행"
    echo "  logs          로그 보기"
    echo "  status        데이터베이스 상태 확인"
    echo "  backup        데이터베이스 백업"
    echo "  restore       데이터베이스 복원"
    echo "  help          이 도움말 표시"
}

# SQL 접속
sql_connect() {
    echo "PostgreSQL에 접속 중..."
    docker exec -it ${CONTAINER_NAME} psql -U ${USER} -d ${DB}
}

# postgres SQL 접속
postgres_sql_connect() {
    echo "PostgreSQL에 postgres로 접속 중..."
    docker exec -it ${CONTAINER_NAME} psql -U postgres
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
case "$1" in
    sql)
        sql_connect
        ;;
    postgres-sql)
        postgres_sql_connect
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
        echo "알 수 없는 명령: $1"
        show_help
        exit 1
        ;;
esac