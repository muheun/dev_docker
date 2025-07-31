#!/bin/bash

# PostgreSQL 사용자 생성 스크립트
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
    exit 1
fi

NEW_USER=$1
NEW_PASSWORD=$2
NEW_DATABASE=$3

echo "새 사용자 생성 중..."
echo "사용자: $NEW_USER"
echo "데이터베이스: $NEW_DATABASE"

# SQL 명령 실행
docker exec ${CONTAINER_NAME} psql -U ${USER} -d postgres << EOF
-- 사용자 생성
CREATE USER ${NEW_USER} WITH PASSWORD '${NEW_PASSWORD}';

-- 데이터베이스 생성
CREATE DATABASE ${NEW_DATABASE} OWNER ${NEW_USER} ENCODING '${ENCODING}' LC_COLLATE '${COLLATION}' LC_CTYPE '${COLLATION}';

-- 권한 부여
GRANT ALL PRIVILEGES ON DATABASE ${NEW_DATABASE} TO ${NEW_USER};

-- 확인
\du ${NEW_USER}
\l ${NEW_DATABASE}
EOF

if [ $? -eq 0 ]; then
    echo ""
    echo "사용자가 성공적으로 생성되었습니다!"
    echo "접속 테스트: docker exec -it ${CONTAINER_NAME} psql -U $NEW_USER -d $NEW_DATABASE"
else
    echo "오류: 사용자 생성 실패"
    exit 1
fi