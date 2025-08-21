#!/bin/bash

# PostgreSQL 백업 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "PostgreSQL 백업" "$SERVICE_DIR"

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# 기존 백업 목록 표시 함수
show_backup_list() {
    print_section "백업 목록"
    if [ -d "${BACKUP_DIR}" ]; then
        for dir in ${BACKUP_DIR}/*/; do
            if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ]; then
                dirname=$(basename "$dir")
                if [ -f "${dir}backup.sql.gz" ]; then
                    FILE_SIZE=$(ls -lh "${dir}backup.sql.gz" | awk '{print $5}')
                    DATABASE_NAME=$(grep '"database"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                    TYPE=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4)
                    
                    echo "  $dirname"
                    echo "    타입: $TYPE"
                    echo "    데이터베이스: $DATABASE_NAME"
                    echo "    날짜: $DATE"
                    echo "    크기: $FILE_SIZE"
                    echo ""
                fi
            fi
        done 2>/dev/null || echo "  백업이 없습니다."
    else
        echo "  백업 디렉토리가 없습니다."
    fi
}

# 백업 모드 결정
BACKUP_MODE=""
TARGET_DB=""

# 파라미터 처리
case "$1" in
    --help|-h)
        echo -e "${GREEN}PostgreSQL 백업 도구${NC}"
        echo ""
        echo "사용법: $0 [옵션] [데이터베이스명]"
        echo ""
        echo -e "${BLUE}옵션:${NC}"
        echo "  list           백업 목록 보기"
        echo "  all            모든 데이터베이스 백업"
        echo "  [데이터베이스명]  특정 데이터베이스 백업"
        echo "  -h|--help      이 도움말 표시"
        echo ""
        echo -e "${BLUE}예제:${NC}"
        echo "  $0              # 대화형 모드"
        echo "  $0 list         # 백업 목록 보기"
        echo "  $0 all          # 모든 데이터베이스 백업"
        echo "  $0 ${DB}        # 특정 데이터베이스 백업"
        exit 0
        ;;
    list)
        show_backup_list
        exit 0
        ;;
    all)
        BACKUP_MODE="all"
        TARGET_DB="all_databases"
        ;;
    "")
        # 대화형 모드
        print_info "대화형 백업 모드를 시작합니다."
        
        # PostgreSQL 전용 백업 메뉴 구성
        menu_options=(
            "기본 데이터베이스 백업 (${DB})"
            "모든 데이터베이스 백업"
            "특정 데이터베이스 백업"
            "백업 목록 보기"
        )
        
        select_menu_with_cancel "백업 타입 선택" "${menu_options[@]}"
        if [ $? -eq 255 ]; then  # 취소
            exit 0
        fi
        backup_choice=$SELECTED_MENU_INDEX
        
        case "$backup_choice" in
            0)  # 기본 데이터베이스 백업
                BACKUP_MODE="single"
                TARGET_DB="$DB"
                ;;
            1)  # 모든 데이터베이스 백업
                BACKUP_MODE="all"
                TARGET_DB="all_databases"
                ;;
            2)  # 특정 데이터베이스 백업
                BACKUP_MODE="single"
                read_input "백업할 데이터베이스명" "$DB" TARGET_DB
                ;;
            3)  # 백업 목록 보기
                show_backup_list
                exit 0
                ;;
        esac
        ;;
    *)
        BACKUP_MODE="single"
        TARGET_DB=$1
        ;;
esac

# 타임스탬프 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# 백업 디렉토리 생성
BACKUP_PATH="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_DB}"
mkdir -p "$BACKUP_PATH"

print_section "백업 실행"
print_info "대상: ${TARGET_DB}"
print_info "백업 위치: $BACKUP_PATH"

# PostgreSQL 버전 확인
PG_VERSION=$(docker exec ${CONTAINER_NAME} psql -U ${USER} -d postgres -t -c "SELECT version();" | head -1)

# 백업 실행
if [ "$BACKUP_MODE" = "all" ]; then
    print_info "모든 데이터베이스 백업 중..."
    
    # 전체 DB 크기 확인
    DB_SIZE=$(docker exec ${CONTAINER_NAME} psql -U ${USER} -d postgres -t -c "SELECT ROUND(SUM(pg_database_size(datname))/1024/1024, 2) FROM pg_database WHERE datname NOT IN ('template0', 'template1', 'postgres');" | xargs 2>/dev/null)
    DB_SIZE=${DB_SIZE:-100}  # 기본값 설정
    if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE=100  # 숫자가 아닌 경우 기본값
    fi
    print_info "전체 데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
    
    # pg_dumpall 실행
    docker exec ${CONTAINER_NAME} bash -c "
        pg_dumpall -U ${USER} \
            --verbose \
            --no-owner \
            --no-acl \
            --clean \
            | pv -N 'Dumping All DBs' | gzip > /tmp/backup.sql.gz
        
        # 백업 파일을 컨테이너 밖으로 복사
        cp /tmp/backup.sql.gz /var/lib/postgresql/data/backup.sql.gz
    "
else
    print_info "데이터베이스 백업 중: ${TARGET_DB}"
    
    # 데이터베이스 크기 확인
    DB_SIZE=$(docker exec ${CONTAINER_NAME} psql -U ${USER} -d ${TARGET_DB} -t -c "SELECT pg_database_size('${TARGET_DB}') / 1024 / 1024;" | xargs 2>/dev/null)
    DB_SIZE=${DB_SIZE:-50}  # 기본값 설정
    if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE=50  # 숫자가 아닌 경우 기본값
    fi
    print_info "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
    
    # pg_dump 실행
    docker exec ${CONTAINER_NAME} bash -c "
        pg_dump -U ${USER} -d ${TARGET_DB} \
            --verbose \
            --no-owner \
            --no-acl \
            --clean \
            --if-exists \
            | pv -N 'Dumping' | gzip > /tmp/backup.sql.gz
        
        # 백업 파일을 컨테이너 밖으로 복사
        cp /tmp/backup.sql.gz /var/lib/postgresql/data/backup.sql.gz
    "
fi

# 백업 성공 여부 확인
if [ $? -eq 0 ] && [ -f "$SERVICE_DIR/data/backup.sql.gz" ]; then
    # 백업 파일 이동
    mv "$SERVICE_DIR/data/backup.sql.gz" "$BACKUP_PATH/backup.sql.gz"
    
    # 백업 파일 크기 확인
    BACKUP_SIZE=$(ls -lh "$BACKUP_PATH/backup.sql.gz" | awk '{print $5}')
    
    # 백업 정보 저장
    cat > "$BACKUP_PATH/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "database": "${TARGET_DB}",
    "backup_type": "${BACKUP_MODE}",
    "container": "${CONTAINER_NAME}",
    "postgres_version": "${PG_VERSION}",
    "backup_date": "$(date -Iseconds)",
    "file": "backup.sql.gz",
    "backup_size": "${BACKUP_SIZE}",
    "encoding": "${ENCODING}",
    "collation": "${COLLATION}"
}
EOF
    
    print_success "백업이 완료되었습니다!"
    print_info "백업 크기: $BACKUP_SIZE"
    
    # 백업 개수 제한 (최대 7개 유지)
    print_info "백업 정리 중 (최대 7개 유지)..."
    BACKUP_COUNT=$(ls -1d "${BACKUP_DIR}"/*/ 2>/dev/null | wc -l)
    if [ "$BACKUP_COUNT" -gt 7 ]; then
        DELETE_COUNT=$((BACKUP_COUNT - 7))
        print_info "오래된 백업 ${DELETE_COUNT}개를 삭제합니다..."
        ls -1dt "${BACKUP_DIR}"/*/ | tail -n "$DELETE_COUNT" | xargs rm -rf
    fi
    
    print_section "백업 완료"
    print_info "백업 위치: $BACKUP_PATH"
else
    print_error "백업 실패"
    
    # 실패한 디렉토리 정리
    print_warning "실패한 백업 디렉토리를 정리합니다."
    rm -rf "$BACKUP_PATH"
    exit 1
fi