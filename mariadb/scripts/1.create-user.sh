#!/bin/bash

# MariaDB 사용자 생성 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화
init_script "MariaDB 사용자 생성" "$SERVICE_DIR"

# 사용자 정보 수집
if [ $# -eq 0 ]; then
    # 파라미터가 없으면 대화형 모드 (.env 기본값 사용)
    collect_user_info "mariadb" "$USER" "$PASSWORD" "$DATABASE"
    NEW_USER="$USER_INPUT_USERNAME"
    NEW_PASSWORD="$USER_INPUT_PASSWORD"
    NEW_DATABASE="$USER_INPUT_DATABASE"
elif [ $# -lt 3 ]; then
    # 파라미터가 부족하면 사용법 표시 후 대화형 모드
    print_warning "일부 파라미터가 누락되었습니다."
    echo ""
    echo -e "${BLUE}사용법:${NC} $0 <사용자명> <비밀번호> <데이터베이스명>"
    echo -e "${BLUE}예:${NC} $0 testuser test123! testdb"
    echo ""
    echo "누락된 정보를 입력해주세요:"
    
    collect_user_info "mariadb" "${1:-$USER}" "${2:-$PASSWORD}" "${3:-$DATABASE}"
    NEW_USER="$USER_INPUT_USERNAME"
    NEW_PASSWORD="$USER_INPUT_PASSWORD"
    NEW_DATABASE="$USER_INPUT_DATABASE"
else
    # 모든 파라미터가 있으면 기존 방식 유지
    NEW_USER=$1
    NEW_PASSWORD=$2
    NEW_DATABASE=$3
fi

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# MariaDB 준비 상태 확인
print_info "MariaDB 서비스 준비 상태 확인 중..."
for i in {1..30}; do
    if docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SELECT 1" &>/dev/null; then
        print_success "MariaDB가 준비되었습니다!"
        break
    fi
    if [ $i -eq 30 ]; then
        print_error "MariaDB 서비스가 시작되지 않았습니다.\n   컨테이너 로그를 확인하세요: docker logs ${CONTAINER_NAME}"
    fi
    printf "."
    sleep 1
done
echo ""

print_section "새 사용자 생성"
print_info "사용자: $NEW_USER"
print_info "비밀번호: ****"
print_info "데이터베이스: $NEW_DATABASE"
print_info "접속 허용: localhost 및 % (모든 호스트)"

# SQL 명령 실행
docker exec -i ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${ROOT_PASSWORD}' << EOF
-- 사용자 존재 여부 확인
SELECT 'Checking user existence...' AS Status;
SELECT user, host FROM mysql.user WHERE user = '$NEW_USER';

-- 사용자 생성 또는 비밀번호 변경 (% 호스트)
CREATE USER IF NOT EXISTS '$NEW_USER'@'%' IDENTIFIED BY '$NEW_PASSWORD';
ALTER USER '$NEW_USER'@'%' IDENTIFIED BY '$NEW_PASSWORD';

-- localhost 접속도 허용
CREATE USER IF NOT EXISTS '$NEW_USER'@'localhost' IDENTIFIED BY '$NEW_PASSWORD';
ALTER USER '$NEW_USER'@'localhost' IDENTIFIED BY '$NEW_PASSWORD';

-- 데이터베이스 생성 (없으면)
CREATE DATABASE IF NOT EXISTS \\\`$NEW_DATABASE\\\` 
    DEFAULT CHARACTER SET ${CHARSET} 
    DEFAULT COLLATE ${COLLATION};

-- 권한 부여
GRANT ALL PRIVILEGES ON \\\`$NEW_DATABASE\\\`.* TO '$NEW_USER'@'%';
GRANT ALL PRIVILEGES ON \\\`$NEW_DATABASE\\\`.* TO '$NEW_USER'@'localhost';

-- 추가 권한 (프로시저 생성 등)
GRANT CREATE ROUTINE, ALTER ROUTINE, EXECUTE ON \\\`$NEW_DATABASE\\\`.* TO '$NEW_USER'@'%';
GRANT CREATE ROUTINE, ALTER ROUTINE, EXECUTE ON \\\`$NEW_DATABASE\\\`.* TO '$NEW_USER'@'localhost';

-- 권한 적용
FLUSH PRIVILEGES;

-- 결과 확인
SELECT 'User privileges:' AS Status;
SHOW GRANTS FOR '$NEW_USER'@'%';

SELECT 'User created/updated successfully!' AS Status;
EOF
"

if [ $? -eq 0 ]; then
    print_info "연결을 테스트합니다..."
    
    # 컨테이너 내부에서 연결 테스트
    if docker exec -i ${CONTAINER_NAME} mariadb -u${NEW_USER} -p"${NEW_PASSWORD}" ${NEW_DATABASE} -e "SELECT USER(), DATABASE();" 2>/dev/null | grep -q ${NEW_USER}; then
        print_success "연결 성공!"
        
        CONNECTION_INFO="호스트: localhost
포트: ${PORT}
사용자: ${NEW_USER}
비밀번호: ${NEW_PASSWORD}
데이터베이스: ${NEW_DATABASE}

접속 방법:
1. 컨테이너 내부: docker exec -it ${CONTAINER_NAME} mariadb -u${NEW_USER} -p${NEW_PASSWORD} ${NEW_DATABASE}
2. 호스트에서: mariadb -h127.0.0.1 -P${PORT} -u${NEW_USER} -p${NEW_PASSWORD} ${NEW_DATABASE}
3. CLI 도구: ./scripts/cli.sh sql ${NEW_USER} ${NEW_DATABASE}"

        print_completion "MariaDB" "사용자 생성" "$CONNECTION_INFO"
    else
        print_warning "연결 테스트 실패"
        print_info "사용자가 생성되었지만 연결에 문제가 있을 수 있습니다."
        print_info "권한 확인: docker exec -it ${CONTAINER_NAME} mariadb -uroot -p\"${ROOT_PASSWORD}\" -e \"SHOW GRANTS FOR '$NEW_USER'@'%';\""
    fi
else
    print_error "사용자 생성 중 오류가 발생했습니다."
fi