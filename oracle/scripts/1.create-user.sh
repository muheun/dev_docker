#!/bin/bash

# Oracle 사용자 생성 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Oracle 환경변수는 Dockerfile에서 영구 설정되어 있음

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo -e "${RED}오류: .env 파일을 찾을 수 없습니다.${NC}"
    exit 1
fi

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
    echo "먼저 서비스를 시작하세요: ./scripts/start.sh"
    exit 1
fi

echo -e "${GREEN}Oracle 개발 사용자 생성 스크립트${NC}"
echo ""

# 데이터베이스 준비 상태 확인
echo -e "${BLUE}데이터베이스 상태 확인 중...${NC}"
DB_READY=$(docker exec ${CONTAINER_NAME} bash -l -c "
    echo 'SELECT 1 FROM DUAL;' | sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba 2>/dev/null | grep -q '^[[:space:]]*1[[:space:]]*$' && echo 'OK'
" 2>/dev/null)

if [ "$DB_READY" != "OK" ]; then
    echo -e "${RED}오류: 데이터베이스가 아직 준비되지 않았습니다.${NC}"
    echo "잠시 후 다시 시도해주세요."
    exit 1
fi

# Oracle 11g는 PDB를 지원하지 않음
echo -e "${BLUE}데이터베이스 구성 확인 중...${NC}"
echo "Oracle 11g XE 단일 인스턴스 모드"

# 기존 사용자 확인
echo ""
echo -e "${BLUE}기존 사용자 확인 중...${NC}"
USER_EXISTS=$(docker exec ${CONTAINER_NAME} bash -l -c "
    echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${APP_USER}');\" | \
    sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba | \
    grep -i \"^${APP_USER}\" | head -1
" 2>/dev/null)

if [ -n "$USER_EXISTS" ]; then
    echo -e "${YELLOW}사용자 ${APP_USER}가 이미 존재합니다.${NC}"
    echo -n "기존 사용자를 삭제하고 다시 생성하시겠습니까? (y/N): "
    read -r confirm
    if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
        echo "사용자 생성이 취소되었습니다."
        exit 0
    fi
    
    echo -e "${YELLOW}기존 사용자 삭제 중...${NC}"
    docker exec ${CONTAINER_NAME} bash -l -c "
        sqlplus -s sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba <<EOF
        DROP USER ${APP_USER} CASCADE;
        EXIT;
EOF
    " > /dev/null 2>&1
fi

# 사용자 생성
echo ""
echo -e "${BLUE}새 사용자 생성 중...${NC}"
echo "  사용자명: ${APP_USER}"
echo "  비밀번호: ${APP_PASSWORD}"

CREATE_USER_RESULT=$(docker exec ${CONTAINER_NAME} bash -l -c "
    sqlplus sys/${SYS_PASSWORD}@localhost:1521/XE as sysdba <<EOF
    -- 사용자 생성
    CREATE USER ${APP_USER} IDENTIFIED BY \"${APP_PASSWORD}\"
    DEFAULT TABLESPACE USERS
    TEMPORARY TABLESPACE TEMP
    QUOTA UNLIMITED ON USERS;
    
    -- 기본 권한 부여
    GRANT CONNECT, RESOURCE TO ${APP_USER};
    
    -- 추가 권한 부여
    GRANT CREATE VIEW TO ${APP_USER};
    GRANT CREATE SYNONYM TO ${APP_USER};
    GRANT CREATE PROCEDURE TO ${APP_USER};
    GRANT CREATE SEQUENCE TO ${APP_USER};
    GRANT CREATE TRIGGER TO ${APP_USER};
    GRANT CREATE TYPE TO ${APP_USER};
    GRANT CREATE SESSION TO ${APP_USER};
    
    -- Oracle 11g에서는 DEBUG 권한이 다름
    -- GRANT DEBUG CONNECT SESSION TO ${APP_USER};
    -- GRANT DEBUG ANY PROCEDURE TO ${APP_USER};
    
    -- 확인
    SELECT USERNAME, ACCOUNT_STATUS, DEFAULT_TABLESPACE 
    FROM DBA_USERS 
    WHERE USERNAME = UPPER('${APP_USER}');
    
    EXIT;
EOF
" 2>&1)

# 결과 확인
if echo "$CREATE_USER_RESULT" | grep -q "User created"; then
    echo -e "${GREEN}✓ 사용자가 성공적으로 생성되었습니다!${NC}"
    
    # 샘플 테이블 생성
    echo ""
    echo -e "${BLUE}샘플 테이블 생성 중...${NC}"
    
    docker exec ${CONTAINER_NAME} bash -l -c "
        sqlplus ${APP_USER}/${APP_PASSWORD}@localhost:1521/XE <<EOF
        -- 샘플 테이블 생성
        CREATE TABLE employees (
            employee_id    NUMBER(6) PRIMARY KEY,
            first_name     VARCHAR2(50),
            last_name      VARCHAR2(50) NOT NULL,
            email          VARCHAR2(100) UNIQUE NOT NULL,
            phone_number   VARCHAR2(20),
            hire_date      DATE NOT NULL,
            salary         NUMBER(8,2),
            department_id  NUMBER(4),
            created_at     TIMESTAMP DEFAULT SYSTIMESTAMP,
            updated_at     TIMESTAMP DEFAULT SYSTIMESTAMP
        );
        
        -- 시퀀스 생성
        CREATE SEQUENCE employees_seq
        START WITH 1
        INCREMENT BY 1
        NOCACHE
        NOCYCLE;
        
        -- 샘플 데이터 삽입
        INSERT INTO employees (employee_id, first_name, last_name, email, phone_number, hire_date, salary, department_id)
        VALUES (employees_seq.NEXTVAL, '길동', '홍', 'gildong.hong@example.com', '010-1234-5678', SYSDATE, 50000, 10);
        
        INSERT INTO employees (employee_id, first_name, last_name, email, phone_number, hire_date, salary, department_id)
        VALUES (employees_seq.NEXTVAL, '영희', '김', 'younghee.kim@example.com', '010-2345-6789', SYSDATE-30, 55000, 20);
        
        INSERT INTO employees (employee_id, first_name, last_name, email, phone_number, hire_date, salary, department_id)
        VALUES (employees_seq.NEXTVAL, '철수', '이', 'chulsoo.lee@example.com', '010-3456-7890', SYSDATE-60, 60000, 10);
        
        COMMIT;
        
        -- 확인
        SELECT COUNT(*) AS total_employees FROM employees;
        
        EXIT;
EOF
    " > /dev/null 2>&1
    
    echo -e "${GREEN}✓ 샘플 테이블이 생성되었습니다!${NC}"
    
    # 접속 정보 출력
    echo ""
    echo -e "${GREEN}Oracle 접속 정보:${NC}"
    echo "--------------------------------"
    echo "호스트: localhost"
    echo "포트: ${PORT}"
    echo "서비스명: XE"
    echo "사용자: ${APP_USER}"
    echo "비밀번호: ${APP_PASSWORD}"
    echo ""
    echo -e "${BLUE}접속 방법:${NC}"
    echo "1. SQL*Plus: ./scripts/cli.sh sql ${APP_USER} ${APP_PASSWORD}"
    echo "2. SQL Developer: jdbc:oracle:thin:@localhost:${PORT}:XE"
    echo "3. DBeaver: jdbc:oracle:thin:@localhost:${PORT}/XE"
    
else
    echo -e "${RED}✗ 사용자 생성 실패${NC}"
    echo "오류 내용:"
    echo "$CREATE_USER_RESULT" | grep -E "ORA-|ERROR" || echo "$CREATE_USER_RESULT"
    exit 1
fi