#!/bin/bash

echo "=================================================="
echo " MariaDB 사용자 생성 스크립트"
echo "=================================================="
echo ""

# 컨테이너 이름 설정
CONTAINER_NAME="${MARIADB1_CONTAINER_NAME:-dev-mariadb1}"

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo "오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!"
    echo "먼저 컨테이너를 시작하세요:"
    echo "  ./scripts/start-db.sh mariadb"
    exit 1
fi

# .env 파일이 있으면 환경 변수 로드
if [ -f .env ]; then
    # MARIADB1_ 로 시작하는 변수만 로드
    export $(grep -E '^MARIADB1_' .env | xargs)
fi

# 명령줄에서 사용자명, 비밀번호, 데이터베이스를 가져오거나 .env의 기본값 사용
USERNAME=${1:-${MARIADB1_USER:-devuser}}
PASSWORD=${2:-${MARIADB1_PASSWORD:-dev123!}}
DATABASE=${3:-${MARIADB1_DATABASE:-devdb}}

echo "사용자를 생성합니다..."
echo "  사용자명: ${USERNAME}"
echo "  비밀번호: ****"
echo "  데이터베이스: ${DATABASE}"
echo ""

# MariaDB에서 사용자 생성
docker exec -it ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${MARIADB1_ROOT_PASSWORD}' << EOF
-- 사용자 존재 여부 확인 및 생성/업데이트
SELECT 'Checking user existence...' AS Status;
SELECT user, host FROM mysql.user WHERE user = '${USERNAME}';

-- 사용자 생성 또는 비밀번호 변경
CREATE USER IF NOT EXISTS '${USERNAME}'@'%' IDENTIFIED BY '${PASSWORD}';
ALTER USER '${USERNAME}'@'%' IDENTIFIED BY '${PASSWORD}';

-- localhost 접속도 허용
CREATE USER IF NOT EXISTS '${USERNAME}'@'localhost' IDENTIFIED BY '${PASSWORD}';
ALTER USER '${USERNAME}'@'localhost' IDENTIFIED BY '${PASSWORD}';

-- 데이터베이스 생성 (없으면)
CREATE DATABASE IF NOT EXISTS \\\`${DATABASE}\\\` DEFAULT CHARACTER SET ${MARIADB1_CHARSET:-utf8mb4} COLLATE ${MARIADB1_COLLATION:-utf8mb4_unicode_ci};

-- 권한 부여
GRANT ALL PRIVILEGES ON \\\`${DATABASE}\\\`.* TO '${USERNAME}'@'%';
GRANT ALL PRIVILEGES ON \\\`${DATABASE}\\\`.* TO '${USERNAME}'@'localhost';

-- 추가 권한 (프로시저 생성 등)
GRANT CREATE ROUTINE, ALTER ROUTINE, EXECUTE ON \\\`${DATABASE}\\\`.* TO '${USERNAME}'@'%';
GRANT CREATE ROUTINE, ALTER ROUTINE, EXECUTE ON \\\`${DATABASE}\\\`.* TO '${USERNAME}'@'localhost';

-- 권한 적용
FLUSH PRIVILEGES;

-- 결과 확인
SELECT 'User privileges:' AS Status;
SHOW GRANTS FOR '${USERNAME}'@'%';

SELECT 'User created/updated successfully!' AS Status;
EOF
"

if [ $? -eq 0 ]; then
    echo ""
    echo "연결을 테스트합니다..."
    
    # 컨테이너 내부에서 연결 테스트
    if docker exec -it ${CONTAINER_NAME} mariadb -u${USERNAME} -p"${PASSWORD}" ${DATABASE} -e "SELECT USER(), DATABASE();" 2>/dev/null | grep -q ${USERNAME}; then
        echo "✓ 연결 성공!"
        echo ""
        echo "다음 명령어로 연결할 수 있습니다:"
        echo "  docker exec -it ${CONTAINER_NAME} mariadb -u${USERNAME} -p'${PASSWORD}' ${DATABASE}"
        echo ""
        echo "또는 CLI 도구 사용:"
        echo "  ./scripts/mariadb-cli.sh sql ${USERNAME} ${DATABASE}"
        echo ""
        echo "컨테이너 외부에서:"
        echo "  mariadb -h localhost -P ${MARIADB1_PORT:-13306} -u${USERNAME} -p'${PASSWORD}' ${DATABASE}"
    else
        echo "✗ 연결 테스트 실패."
        echo ""
        echo "사용자가 생성되었지만 연결에 문제가 있을 수 있습니다."
        echo "권한을 확인해보세요:"
        echo "  docker exec -it ${CONTAINER_NAME} mariadb -uroot -p'${MARIADB1_ROOT_PASSWORD}' -e \"SHOW GRANTS FOR '${USERNAME}'@'%';\""
    fi
else
    echo ""
    echo "✗ 사용자 생성 중 오류가 발생했습니다."
    exit 1
fi