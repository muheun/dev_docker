#!/bin/bash

# PostgreSQL 사용자 생성 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화
init_script "PostgreSQL 사용자 생성" "$SERVICE_DIR"

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# 사용자 정보 수집
if [ $# -eq 0 ]; then
    # 파라미터가 없으면 대화형 모드 (.env 기본값 사용)
    collect_user_info "postgres" "$USER" "$PASSWORD" "$DB"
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
    
    collect_user_info "postgres" "${1:-$USER}" "${2:-$PASSWORD}" "${3:-$DB}"
    NEW_USER="$USER_INPUT_USERNAME"
    NEW_PASSWORD="$USER_INPUT_PASSWORD"
    NEW_DATABASE="$USER_INPUT_DATABASE"
else
    # 모든 파라미터가 있으면 기존 방식 유지
    NEW_USER=$1
    NEW_PASSWORD=$2
    NEW_DATABASE=$3
fi

print_section "새 사용자 생성"
print_info "사용자: $NEW_USER"
print_info "데이터베이스: $NEW_DATABASE"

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
    print_success "사용자가 성공적으로 생성되었습니다!"
    
    # 연결 테스트
    print_info "연결을 테스트합니다..."
    if docker exec ${CONTAINER_NAME} psql -U ${NEW_USER} -d ${NEW_DATABASE} -c "SELECT current_user, current_database();" >/dev/null 2>&1; then
        print_success "연결 테스트 성공!"
        
        CONNECTION_INFO="호스트: localhost
포트: ${PORT}
사용자: ${NEW_USER}
비밀번호: ${NEW_PASSWORD}
데이터베이스: ${NEW_DATABASE}
인코딩: ${ENCODING}
콜레이션: ${COLLATION}

접속 방법:
1. 컨테이너 내부: docker exec -it ${CONTAINER_NAME} psql -U ${NEW_USER} -d ${NEW_DATABASE}
2. 호스트에서: psql -h localhost -p ${PORT} -U ${NEW_USER} -d ${NEW_DATABASE}
3. CLI 도구: ./scripts/cli.sh sql ${NEW_USER} ${NEW_DATABASE}"

        print_completion "PostgreSQL" "사용자 생성" "$CONNECTION_INFO"
    else
        print_warning "연결 테스트 실패"
        print_info "사용자가 생성되었지만 연결에 문제가 있을 수 있습니다."
    fi
else
    print_error "사용자 생성 실패"
fi