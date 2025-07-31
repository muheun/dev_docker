#!/bin/bash

# MariaDB CLI 도구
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
    echo "  sql                    root로 MariaDB 접속"
    echo "  sql [user]             사용자로 접속 (비밀번호 입력)"
    echo "  sql [user] [pass]      사용자로 접속"
    echo "  sql [user] [pass] [db] 특정 DB로 접속"
    echo "  exec [cmd]             컨테이너에서 명령 실행"
    echo "  logs          로그 보기"
    echo "  status        데이터베이스 상태 확인"
    echo "  backup        데이터베이스 백업"
    echo "  restore       데이터베이스 복원"
    echo "  help          이 도움말 표시"
}

# SQL 접속
sql_connect() {
    local username="${1}"
    local password="${2}"
    local database="${3}"
    
    # 파라미터 없으면 root로 접속
    if [ -z "$username" ]; then
        echo "MariaDB에 root로 접속 중..."
        docker exec -it ${CONTAINER_NAME} mariadb -uroot -p${ROOT_PASSWORD}
        return
    fi
    
    # 비밀번호가 없으면 입력 받기
    if [ -z "$password" ]; then
        read -sp "비밀번호를 입력하세요: " password
        echo ""
    fi
    
    # 데이터베이스 옵션
    local db_option=""
    if [ -n "$database" ]; then
        db_option="${database}"
    fi
    
    echo "MariaDB에 ${username}으로 접속 중..."
    docker exec -it ${CONTAINER_NAME} mariadb -u${username} -p${password} ${db_option}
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
    docker exec ${CONTAINER_NAME} mariadb -uroot -p${ROOT_PASSWORD} -e "
    SELECT VERSION() as 'MariaDB Version';
    SHOW DATABASES;
    SELECT Host, User FROM mysql.user WHERE User NOT IN ('mariadb.sys', 'mysql');
    "
}

# 백업
backup() {
    shift
    "$SCRIPT_DIR/backup.sh" "$@"
}

# 복원
restore() {
    shift
    "$SCRIPT_DIR/restore.sh" "$@"
}

# 메인 처리
case "$1" in
    sql)
        shift
        sql_connect "$@"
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
        backup "$@"
        ;;
    restore)
        restore "$@"
        ;;
    help|"")
        show_help
        ;;
    *)
        echo "알 수 없는 명령: $1"
        show_help
        exit 1
        ;;
esac