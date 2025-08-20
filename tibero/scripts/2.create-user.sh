#!/bin/bash

# Tibero 사용자 생성 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화
init_script "Tibero 사용자 생성" "$SERVICE_DIR"

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# 사용자 정보 수집
if [ $# -eq 0 ]; then
    # 파라미터가 없으면 대화형 모드
    collect_user_info "tibero" "${USER:-devuser}" "${PASSWORD:-dev123!}"
    USERNAME="$USER_INPUT_USERNAME"
    PASSWORD="$USER_INPUT_PASSWORD"
elif [ $# -eq 1 ]; then
    # 사용자명만 있으면 비밀번호는 대화형으로
    USERNAME="$1"
    read_input "비밀번호" "${PASSWORD:-dev123!}" PASSWORD "true"
else
    # 기존 방식 유지
    USERNAME="${1:-${USER:-devuser}}"
    PASSWORD="${2:-${PASSWORD:-dev123!}}"
fi

print_section "사용자 생성"
print_info "사용자명: ${USERNAME}"
print_info "비밀번호: ****"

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
print_info "연결을 테스트합니다..."
if docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT USER FROM DUAL;' | tbsql -s ${USERNAME}/${PASSWORD}" 2>/dev/null | grep -qi ${USERNAME}; then
    print_success "연결 성공!"
    
    CONNECTION_INFO="호스트: localhost
포트: ${PORT:-18629}
사용자: ${USERNAME}
비밀번호: ${PASSWORD}

접속 방법:
1. 컨테이너 내부: docker exec -it -u root ${CONTAINER_NAME} su - tibero -c \"tbsql ${USERNAME}/${PASSWORD}\"
2. 호스트에서: tbsql ${USERNAME}/${PASSWORD}@localhost:${PORT:-18629}
3. CLI 도구: ./scripts/cli.sh sql ${USERNAME} ${PASSWORD}"

    print_completion "Tibero" "사용자 생성" "$CONNECTION_INFO"
else
    print_warning "연결 테스트 실패"
    print_info "데이터베이스에 사용자가 존재하는지 확인하는 중..."
    docker exec -it -u root ${CONTAINER_NAME} su - tibero -c "echo \"SELECT USERNAME, ACCOUNT_STATUS FROM DBA_USERS WHERE USERNAME = UPPER('${USERNAME}');\" | tbsql -s sys/tibero" 2>&1
fi