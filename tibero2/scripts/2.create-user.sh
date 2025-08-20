#!/bin/bash

echo -e "\033[0;34m=================================================="
echo " Tibero 사용자 생성 스크립트"
echo "=================================================="
echo -e "\033[0m"

# 스크립트 디렉토리 확인
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo -e "\033[0;31m오류: .env 파일을 찾을 수 없습니다.\033[0m"
    exit 1
fi

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "\033[0;31m오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!\033[0m"
    echo "먼저 컨테이너를 시작하세요:"
    echo "  ./scripts/start.sh"
    exit 1
fi

# 명령줄에서 사용자명과 비밀번호를 가져오거나 .env의 기본값 사용
USERNAME=${1:-${USER:-devuser}}
PASSWORD=${2:-${PASSWORD:-dev123!}}

echo "사용자를 생성합니다..."
echo "  사용자명: ${USERNAME}"
echo "  비밀번호: ****"
echo ""

# Tibero에서 사용자 생성
docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "tbsql sys/tibero << EOF
SET SERVEROUTPUT ON
DECLARE
    v_count NUMBER;
    v_user VARCHAR2(30) := '${USERNAME}';
    v_pass VARCHAR2(100) := '${PASSWORD}';
BEGIN
    -- 사용자 존재 여부 확인
    SELECT COUNT(*) INTO v_count 
    FROM DBA_USERS 
    WHERE USERNAME = UPPER(v_user);
    
    IF v_count = 0 THEN
        -- 사용자 생성
        EXECUTE IMMEDIATE 'CREATE USER ' || v_user || ' IDENTIFIED BY \"' || v_pass || '\"';
        EXECUTE IMMEDIATE 'GRANT CONNECT, RESOURCE, DBA TO ' || v_user;
        DBMS_OUTPUT.PUT_LINE('사용자 ' || v_user || '이(가) 성공적으로 생성되었습니다.');
        DBMS_OUTPUT.PUT_LINE('CONNECT, RESOURCE, DBA 권한을 부여했습니다.');
    ELSE
        DBMS_OUTPUT.PUT_LINE('사용자 ' || v_user || '이(가) 이미 존재합니다.');
        DBMS_OUTPUT.PUT_LINE('');
        DBMS_OUTPUT.PUT_LINE('비밀번호를 변경하려면 다음 명령어를 실행하세요:');
        DBMS_OUTPUT.PUT_LINE('  ALTER USER ' || v_user || ' IDENTIFIED BY \"new_password\";');
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('오류: ' || SQLERRM);
        RAISE;
END;
/
EXIT;
EOF
"

# 연결 테스트
echo ""
echo "연결을 테스트합니다..."
if docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT USER FROM DUAL;' | tbsql -s ${USERNAME}/${PASSWORD}" 2>/dev/null | grep -qi ${USERNAME}; then
    echo -e "\033[0;32m✓ 연결 성공!\033[0m"
    echo ""
    echo "다음 명령어로 연결할 수 있습니다:"
    echo "  docker exec -it -u root ${CONTAINER_NAME} su - tibero -c \"tbsql ${USERNAME}/${PASSWORD}\""
    echo ""
    echo "또는 컨테이너 외부에서:"
    echo "  tbsql ${USERNAME}/${PASSWORD}@localhost:${PORT:-18629}"
else
    echo -e "\033[0;31m✗ 연결 테스트 실패.\033[0m"
    echo ""
    echo "데이터베이스에 사용자가 존재하는지 확인하는 중..."
    docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "echo \"SELECT USERNAME, ACCOUNT_STATUS FROM DBA_USERS WHERE USERNAME = UPPER('${USERNAME}');\" | tbsql -s sys/tibero" 2>&1
fi