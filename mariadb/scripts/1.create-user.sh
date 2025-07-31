#!/bin/bash

# MariaDB 사용자 생성 스크립트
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

# 사용법 표시
if [ $# -lt 3 ]; then
    echo "사용법: $0 <사용자명> <비밀번호> <데이터베이스명>"
    echo "예: $0 testuser test123! testdb"
    echo "예: $0 bot 1234 bot"
    echo ""
    echo "참고: 자동으로 localhost와 % (모든 호스트) 접속을 허용합니다."
    exit 1
fi

NEW_USER=$1
NEW_PASSWORD=$2
NEW_DATABASE=$3

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo "오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다."
    echo "먼저 서비스를 시작하세요: ./scripts/start.sh"
    exit 1
fi

# MariaDB 준비 상태 확인
echo "MariaDB 서비스 준비 상태 확인 중..."
for i in {1..30}; do
    if docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SELECT 1" &>/dev/null; then
        echo " ✓ MariaDB가 준비되었습니다!"
        break
    fi
    if [ $i -eq 30 ]; then
        echo " ✗ MariaDB 서비스가 시작되지 않았습니다."
        echo "컨테이너 로그를 확인하세요: docker logs ${CONTAINER_NAME}"
        exit 1
    fi
    echo -n "."
    sleep 1
done
echo ""

echo "새 사용자 생성 중..."
echo "사용자: $NEW_USER"
echo "비밀번호: $NEW_PASSWORD"
echo "데이터베이스: $NEW_DATABASE"
echo "접속 허용: localhost 및 % (모든 호스트)"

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
    echo ""
    echo "연결을 테스트합니다..."
    
    # 컨테이너 내부에서 연결 테스트
    if docker exec -i ${CONTAINER_NAME} mariadb -u${NEW_USER} -p"${NEW_PASSWORD}" ${NEW_DATABASE} -e "SELECT USER(), DATABASE();" 2>/dev/null | grep -q ${NEW_USER}; then
        echo "✓ 연결 성공!"
        echo ""
        echo "접속 테스트:"
        echo "  컨테이너 내부: docker exec -it ${CONTAINER_NAME} mariadb -u$NEW_USER -p$NEW_PASSWORD $NEW_DATABASE"
        echo "  호스트에서: mariadb -h127.0.0.1 -P${PORT} -u$NEW_USER -p$NEW_PASSWORD $NEW_DATABASE"
        echo ""
        echo "또는 CLI 도구 사용:"
        echo "  ./scripts/cli.sh sql $NEW_USER $NEW_DATABASE"
    else
        echo "✗ 연결 테스트 실패."
        echo ""
        echo "사용자가 생성되었지만 연결에 문제가 있을 수 있습니다."
        echo "권한을 확인해보세요:"
        echo "  docker exec -it ${CONTAINER_NAME} mariadb -uroot -p\"${ROOT_PASSWORD}\" -e \"SHOW GRANTS FOR '$NEW_USER'@'%';\""
    fi
else
    echo ""
    echo "✗ 사용자 생성 중 오류가 발생했습니다."
    exit 1
fi