#!/bin/bash

# Oracle 사용자 생성 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Oracle 개발 사용자 생성" "$SERVICE_DIR"

# Oracle 접속 기본값 주입 (미설정 시 안전한 기본값 사용)
ORACLE_HOST="${ORACLE_HOST:-localhost}"
ORACLE_PORT="${ORACLE_PORT:-1521}"
ORACLE_SERVICE_NAME="${ORACLE_SERVICE_NAME:-XE}"
ORACLE_SID="${ORACLE_SID:-XE}"

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# 데이터베이스 준비 상태 확인
print_info "데이터베이스 상태 확인 중..."
# OS 인증 우선 확인 → 실패 시 비밀번호 방식 확인
DB_READY=$(docker exec ${CONTAINER_NAME} bash -l -c "
    su - oracle -c \"echo 'SELECT 1 FROM DUAL;' | sqlplus -s / as sysdba\" 2>/dev/null | grep -q '^[[:space:]]*1[[:space:]]*$' && echo 'OK'
" 2>/dev/null)

if [ "$DB_READY" != "OK" ]; then
    DB_READY=$(docker exec ${CONTAINER_NAME} bash -l -c "
        echo 'SELECT 1 FROM DUAL;' | sqlplus -s sys/${SYS_PASSWORD}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba 2>/dev/null | grep -q '^[[:space:]]*1[[:space:]]*$' && echo 'OK'
    " 2>/dev/null)
fi

if [ "$DB_READY" != "OK" ]; then
    print_error "데이터베이스가 아직 준비되지 않았습니다.\n   잠시 후 다시 시도해주세요."
fi

print_info "Oracle ${ORACLE_VERSION} (SID: ${ORACLE_SID}) 연결 확인 완료"

# 사용자 정보 수집 (대화형 입력)
if [ $# -eq 0 ]; then
    # 파라미터가 없으면 대화형 모드
    collect_user_info "oracle" "$APP_USER" "$APP_PASSWORD"
    TARGET_USER="$USER_INPUT_USERNAME"
    TARGET_PASSWORD="$USER_INPUT_PASSWORD"
else
    # 파라미터가 있으면 기존 방식 유지
    TARGET_USER="${1:-$APP_USER}"
    TARGET_PASSWORD="${2:-$APP_PASSWORD}"
fi

# 상태 변수 초기화
HAVE_USER=false
KEEP_EXISTING=false

# 기존 사용자 확인
print_info "사용자 존재 여부 확인: $TARGET_USER"
USER_EXISTS=$(docker exec ${CONTAINER_NAME} bash -l -c "
    echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${TARGET_USER}');\" | \
    sqlplus -s sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba | \
    grep -i \"^${TARGET_USER}\" | head -1
" 2>/dev/null)

if [ -n "$USER_EXISTS" ]; then
    print_warning "사용자 ${TARGET_USER}가 이미 존재합니다."
    if confirm "기존 사용자를 삭제하고 다시 생성하시겠습니까?" "N"; then
        print_info "기존 사용자 삭제 중..."
        docker exec ${CONTAINER_NAME} bash -l -c "
            sqlplus -s sys/${SYS_PASSWORD}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
            DROP USER ${TARGET_USER} CASCADE;
            EXIT;
EOF
        " > /dev/null 2>&1
        print_success "기존 사용자 삭제 완료"
    else
        print_info "기존 사용자를 유지하고 다음 단계로 진행합니다."
        KEEP_EXISTING=true
        HAVE_USER=true
    fi
fi

# 사용자 생성 (필요한 경우에만)
if [ "$KEEP_EXISTING" != "true" ]; then
    print_section "새 사용자 생성"
    print_info "사용자명: ${TARGET_USER}"
    print_info "비밀번호: ****"

    CREATE_USER_RESULT=$(docker exec ${CONTAINER_NAME} bash -l -c "
        sqlplus sys/${NEW_SYS_PASSWORD:-${SYS_PASSWORD}}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
        -- 사용자 생성
        CREATE USER ${TARGET_USER} IDENTIFIED BY \"${TARGET_PASSWORD}\"
        DEFAULT TABLESPACE USERS
        TEMPORARY TABLESPACE TEMP
        QUOTA UNLIMITED ON USERS;
        
        -- 기본 권한 부여
        GRANT CONNECT, RESOURCE TO ${TARGET_USER};
        
        -- 추가 권한 부여
        GRANT CREATE VIEW TO ${TARGET_USER};
        GRANT CREATE SYNONYM TO ${TARGET_USER};
        GRANT CREATE PROCEDURE TO ${TARGET_USER};
        GRANT CREATE SEQUENCE TO ${TARGET_USER};
        GRANT CREATE TRIGGER TO ${TARGET_USER};
        GRANT CREATE TYPE TO ${TARGET_USER};
        GRANT CREATE SESSION TO ${TARGET_USER};
        GRANT CREATE TABLE TO ${TARGET_USER};
        
        -- 확인
        SELECT USERNAME, ACCOUNT_STATUS, DEFAULT_TABLESPACE 
        FROM DBA_USERS 
        WHERE USERNAME = UPPER('${TARGET_USER}');
        
        EXIT;
EOF
    " 2>&1)

    if echo "$CREATE_USER_RESULT" | grep -q "User created"; then
        print_success "사용자가 성공적으로 생성되었습니다!"
        HAVE_USER=true
    else
        print_error "사용자 생성 실패\n오류 내용:\n$(echo "$CREATE_USER_RESULT" | grep -E "ORA-|ERROR" || echo "$CREATE_USER_RESULT")"
    fi
fi

# 샘플 테이블 생성(기존 사용자 유지 또는 새 사용자 생성 모두 지원)
if [ "$HAVE_USER" = "true" ]; then
    if confirm "샘플 테이블(employees)을 생성/재생성하시겠습니까?" "y"; then
        print_info "샘플 테이블 생성 중..."
        docker exec ${CONTAINER_NAME} bash -l -c "
            sqlplus -s ${TARGET_USER}/\"${TARGET_PASSWORD}\"@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} <<'SQL'
            WHENEVER OSERROR EXIT 9
            WHENEVER SQLERROR EXIT SQL.SQLCODE

            -- 기존 객체 정리 (없으면 무시)
            BEGIN
              BEGIN EXECUTE IMMEDIATE 'DROP TABLE employees CASCADE CONSTRAINTS'; EXCEPTION WHEN OTHERS THEN IF SQLCODE != -942 THEN RAISE; END IF; END;
              BEGIN EXECUTE IMMEDIATE 'DROP SEQUENCE employees_seq'; EXCEPTION WHEN OTHERS THEN IF SQLCODE != -2289 THEN RAISE; END IF; END;
            END;
            /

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
SQL
        "
        rc=$?
        if [ $rc -eq 0 ]; then
            print_success "샘플 테이블이 생성되었습니다!"
        else
            print_error "샘플 테이블 생성 실패 (종료코드: $rc). 오류 로그를 확인해주세요."
        fi
    fi

    # 접속 정보 출력
    CONNECTION_INFO="호스트: ${ORACLE_HOST}
포트: ${ORACLE_PORT}
SID: ${ORACLE_SID}
서비스명: ${ORACLE_SERVICE_NAME}
사용자: ${TARGET_USER}
비밀번호: ${TARGET_PASSWORD}

접속 방법:
1. SQL*Plus: ./scripts/cli.sh sql ${TARGET_USER} ${TARGET_PASSWORD}
2. SQL Developer: jdbc:oracle:thin:@${ORACLE_HOST}:${ORACLE_PORT}:${ORACLE_SID}
3. DBeaver: jdbc:oracle:thin:@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME}"

    print_completion "Oracle" "사용자 준비" "$CONNECTION_INFO"
fi
