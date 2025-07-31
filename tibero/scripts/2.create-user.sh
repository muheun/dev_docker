#!/bin/bash

# Tibero 사용자 생성 스크립트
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
if [ $# -lt 2 ]; then
    echo "사용법: $0 <사용자명> <비밀번호> [테이블스페이스]"
    echo "예: $0 testuser test123!"
    echo "예: $0 testuser test123! USERS"
    exit 1
fi

NEW_USER=$1
NEW_PASSWORD=$2
TABLESPACE=${3:-USERS}

echo "새 사용자 생성 중..."
echo "사용자: $NEW_USER"
echo "테이블스페이스: $TABLESPACE"

# SQL 명령 실행
docker exec ${CONTAINER_NAME} bash -c "
    source /etc/profile.d/tibero.sh
    
    echo \"
    -- 사용자 생성
    CREATE USER ${NEW_USER} IDENTIFIED BY ${NEW_PASSWORD}
    DEFAULT TABLESPACE ${TABLESPACE}
    TEMPORARY TABLESPACE TEMP;
    
    -- 권한 부여
    GRANT CONNECT, RESOURCE TO ${NEW_USER};
    GRANT UNLIMITED TABLESPACE TO ${NEW_USER};
    
    -- 확인
    SELECT username, default_tablespace, temporary_tablespace 
    FROM dba_users 
    WHERE username = UPPER('${NEW_USER}');
    \" | tbsql -s sys/tibero
"

if [ $? -eq 0 ]; then
    echo ""
    echo "사용자가 성공적으로 생성되었습니다!"
    echo "접속 테스트: docker exec -it ${CONTAINER_NAME} bash -c \"source /etc/profile.d/tibero.sh && tbsql $NEW_USER/$NEW_PASSWORD\""
else
    echo "오류: 사용자 생성 실패"
    exit 1
fi