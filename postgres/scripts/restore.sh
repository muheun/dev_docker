#!/bin/bash

# PostgreSQL 복원 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화
init_script "PostgreSQL 복원" "$SERVICE_DIR"

# BACKUP_DIR을 절대 경로로 변환
if [[ "$BACKUP_DIR" == ./* ]]; then
    BACKUP_DIR="${SERVICE_DIR}/${BACKUP_DIR#./}"
elif [[ "$BACKUP_DIR" != /* ]]; then
    BACKUP_DIR="${SERVICE_DIR}/$BACKUP_DIR"
fi

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# 파라미터 처리
case "$1" in
    --help|-h)
        echo -e "${GREEN}PostgreSQL 복원 도구${NC}"
        echo ""
        echo "사용법: $0 [옵션] [백업 경로] [타겟 데이터베이스]"
        echo ""
        echo -e "${BLUE}옵션:${NC}"
        echo "  list                백업 목록 보기"
        echo "  [백업 경로]         특정 백업에서 복원"
        echo "  [파일 경로]         외부 백업 파일 복원"
        echo "  -h|--help           이 도움말 표시"
        echo ""
        echo -e "${BLUE}예제:${NC}"
        echo "  $0                              # 대화형 백업 선택"
        echo "  $0 list                         # 백업 목록 보기"
        echo "  $0 20241230_143144_devdb        # 특정 백업 복원"
        echo "  $0 /path/backup.sql.gz          # 외부 파일 복원"
        exit 0
        ;;
    list)
        print_section "백업 목록"
        if [ -d "${BACKUP_DIR}" ]; then
            for dir in ${BACKUP_DIR}/*/; do
                if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ] && [ -f "${dir}backup.sql.gz" ]; then
                    dirname=$(basename "$dir")
                    FILE_SIZE=$(ls -lh "${dir}backup.sql.gz" | awk '{print $5}')
                    DATABASE=$(grep '"database"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                    TYPE=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4)
                    
                    echo "  $dirname"
                    echo "    타입: $TYPE"
                    echo "    데이터베이스: $DATABASE"
                    echo "    날짜: $DATE"
                    echo "    크기: $FILE_SIZE"
                    echo ""
                fi
            done 2>/dev/null || echo "  백업이 없습니다."
        else
            echo "  백업 디렉토리가 없습니다."
        fi
        exit 0
        ;;
    "")
        # 대화형 모드
        print_info "대화형 복원 모드를 시작합니다."
        
        select_backup "$BACKUP_DIR" "PostgreSQL" "backup.sql.gz"
        if [ $? -ne 0 ]; then
            exit 0
        fi
        BACKUP_SOURCE="$SELECTED_BACKUP"
        ;;
    *)
        BACKUP_SOURCE=$1
        TARGET_DB=$2
        ;;
esac

# 백업 소스 확인
EXTERNAL_FILE=false
if [ -f "$BACKUP_SOURCE" ]; then
    # 외부 파일인 경우
    EXTERNAL_FILE=true
    BACKUP_FILE="$BACKUP_SOURCE"
    BACKUP_INFO=""
    print_info "외부 백업 파일에서 복원: $BACKUP_FILE"
elif [ -d "$BACKUP_SOURCE" ] || [ -d "${BACKUP_DIR}/$(basename "$BACKUP_SOURCE")" ]; then
    # 내부 백업 디렉토리인 경우
    if [ -d "$BACKUP_SOURCE" ]; then
        BACKUP_PATH="$BACKUP_SOURCE"
    else
        BACKUP_PATH="${BACKUP_DIR}/$(basename "$BACKUP_SOURCE")"
    fi
    
    BACKUP_FILE="${BACKUP_PATH}/backup.sql.gz"
    BACKUP_INFO="${BACKUP_PATH}/backup_info.json"
    
    if [ ! -f "$BACKUP_FILE" ]; then
        print_error "백업 파일이 없습니다: $BACKUP_FILE"
        exit 1
    fi
    
    print_info "백업에서 복원: $(basename "$BACKUP_PATH")"
else
    print_error "백업을 찾을 수 없습니다: $BACKUP_SOURCE"
    print_info ""
    print_info "사용 가능한 백업 목록을 보려면: $0 list"
    exit 1
fi

# 백업 정보 표시
if [ -n "$BACKUP_INFO" ] && [ -f "$BACKUP_INFO" ]; then
    print_section "백업 정보"
    DATABASE=$(grep '"database"' "$BACKUP_INFO" | cut -d'"' -f4)
    TYPE=$(grep '"backup_type"' "$BACKUP_INFO" | cut -d'"' -f4)
    DATE=$(grep '"backup_date"' "$BACKUP_INFO" | cut -d'"' -f4)
    print_info "데이터베이스: $DATABASE"
    print_info "타입: $TYPE"
    print_info "날짜: $DATE"
fi

# 대상 데이터베이스 결정
if [ -n "$TARGET_DB" ]; then
    TARGET_DB_NAME="$TARGET_DB"
elif [ -n "$DATABASE" ]; then
    TARGET_DB_NAME="$DATABASE"
else
    TARGET_DB_NAME="$DB"
fi

print_info "복원 대상 데이터베이스: $TARGET_DB_NAME"

# 복원 확인
print_warning "이 작업은 기존 데이터베이스 '$TARGET_DB_NAME'를 완전히 덮어씁니다!"
print_warning "모든 기존 연결이 종료되고 데이터베이스가 재생성됩니다."
if ! confirm "복원을 진행하시겠습니까?" "N"; then
    print_info "복원이 취소되었습니다."
    exit 0
fi

# 외부 파일 복원 함수
restore_external_file() {
    local FILE_PATH=$1
    local TARGET_DB_NAME=$2
    
    print_section "외부 파일 복원 준비"
    
    # 파일을 컨테이너로 복사
    print_info "백업 파일을 컨테이너로 복사 중..."
    docker cp "$FILE_PATH" "${CONTAINER_NAME}:/tmp/restore.sql.gz"
    
    # 파일 크기 확인
    FILE_SIZE=$(stat -c%s "$FILE_PATH" 2>/dev/null || stat -f%z "$FILE_PATH" 2>/dev/null)
    FILE_SIZE_MB=$((FILE_SIZE / 1024 / 1024))
    
    print_section "복원 실행"
    print_info "백업 파일 크기: ${FILE_SIZE_MB}MB (압축)"
    
    # 복원 실행
    docker exec ${CONTAINER_NAME} bash -c "
        # 기존 연결 종료
        psql -U ${USER} -d postgres -c \"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '${TARGET_DB_NAME}' AND pid <> pg_backend_pid();\" 2>/dev/null || true
        
        # 데이터베이스 재생성
        dropdb -U ${USER} ${TARGET_DB_NAME} --if-exists
        createdb -U ${USER} ${TARGET_DB_NAME}
        
        # 복원
        pv -s ${FILE_SIZE} < /tmp/restore.sql.gz | gunzip | psql -U ${USER} -d ${TARGET_DB_NAME}
        
        # 임시 파일 삭제
        rm -f /tmp/restore.sql.gz
    "
    
    if [ $? -eq 0 ]; then
        print_success "복원이 완료되었습니다!"
        
        # 테이블 수 확인
        TABLE_COUNT=$(docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${TARGET_DB_NAME} -t -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public';" 2>/dev/null | xargs)
        print_info "복원된 테이블 수: $TABLE_COUNT"
    else
        print_error "복원 중 오류가 발생했습니다."
        exit 1
    fi
}

# 내부 백업 복원 함수
restore_internal_backup() {
    local BACKUP_NAME=$1
    local BACKUP_PATH="${BACKUP_DIR}/${BACKUP_NAME}"
    local TARGET_DB_NAME=$2
    
    print_section "백업 복원 준비"
    
    # 백업 파일을 컨테이너 접근 가능한 위치로 복사
    print_info "백업 파일 준비 중..."
    cp "${BACKUP_PATH}/backup.sql.gz" "${SERVICE_DIR}/data/restore.sql.gz"
    
    # 파일 크기 확인
    FILE_SIZE=$(stat -c%s "${BACKUP_PATH}/backup.sql.gz" 2>/dev/null || stat -f%z "${BACKUP_PATH}/backup.sql.gz" 2>/dev/null)
    FILE_SIZE_MB=$((FILE_SIZE / 1024 / 1024))
    
    print_section "복원 실행"
    print_info "백업 파일 크기: ${FILE_SIZE_MB}MB (압축)"
    
    # 복원 실행
    docker exec ${CONTAINER_NAME} bash -c "
        # 기존 연결 종료
        psql -U ${USER} -d postgres -c \"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '${TARGET_DB_NAME}' AND pid <> pg_backend_pid();\" 2>/dev/null || true
        
        # 데이터베이스 재생성
        dropdb -U ${USER} ${TARGET_DB_NAME} --if-exists
        createdb -U ${USER} ${TARGET_DB_NAME}
        
        # 복원
        pv -s ${FILE_SIZE} < /var/lib/postgresql/data/restore.sql.gz | gunzip | psql -U ${USER} -d ${TARGET_DB_NAME}
        
        # 임시 파일 삭제
        rm -f /var/lib/postgresql/data/restore.sql.gz
    "
    
    # 호스트의 임시 파일도 삭제
    rm -f "${SERVICE_DIR}/data/restore.sql.gz"
    
    if [ $? -eq 0 ]; then
        print_success "복원이 완료되었습니다!"
        
        # 테이블 수 확인
        TABLE_COUNT=$(docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${TARGET_DB_NAME} -t -c "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='public';" 2>/dev/null | xargs)
        print_info "복원된 테이블 수: $TABLE_COUNT"
    else
        print_error "복원 중 오류가 발생했습니다."
        exit 1
    fi
}

# 복원 실행
if [ "$EXTERNAL_FILE" = true ]; then
    restore_external_file "$BACKUP_FILE" "$TARGET_DB_NAME"
else
    BACKUP_NAME=$(basename "$BACKUP_PATH")
    restore_internal_backup "$BACKUP_NAME" "$TARGET_DB_NAME"
fi


