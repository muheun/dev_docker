#!/bin/bash

# MariaDB 백업 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "MariaDB 백업" "$SERVICE_DIR"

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
        echo -e "${GREEN}MariaDB 백업 도구${NC}"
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
        echo "  $0 ${DATABASE}        # 특정 데이터베이스 백업"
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
        
        # MariaDB 전용 백업 메뉴 구성
        menu_options=(
            "기본 데이터베이스 백업 (${DATABASE})"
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
                TARGET_DB="$DATABASE"
                ;;
            1)  # 모든 데이터베이스 백업
                BACKUP_MODE="all"
                TARGET_DB="all_databases"
                ;;
            2)  # 특정 데이터베이스 백업
                BACKUP_MODE="single"
                read_input "백업할 데이터베이스명" "$DATABASE" TARGET_DB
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

# 데이터베이스 존재 확인
if [ "$BACKUP_MODE" = "single" ] && [ "$TARGET_DB" != "$DATABASE" ]; then
    print_info "데이터베이스 존재 여부 확인 중: $TARGET_DB"
    DB_EXISTS=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SHOW DATABASES LIKE '${TARGET_DB}';" -s 2>/dev/null)
    
    if [ -z "$DB_EXISTS" ]; then
        print_error "데이터베이스 '${TARGET_DB}'가 존재하지 않습니다."
        print_info "사용 가능한 데이터베이스를 확인하려면 다음 명령을 실행하세요:"
        print_info "  ./scripts/cli.sh sql root"
        print_info "  MariaDB> SHOW DATABASES;"
        exit 1
    fi
fi

# 타임스탬프 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# 백업 디렉토리 생성
BACKUP_PATH="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_DB}"
mkdir -p "$BACKUP_PATH"

print_section "백업 실행"
print_info "대상: ${TARGET_DB}"
print_info "백업 위치: $BACKUP_PATH"

# MariaDB 버전 확인
MARIADB_VERSION=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SELECT VERSION();" -s 2>/dev/null | tail -1)

# 백업 실행
if [ "$BACKUP_MODE" = "all" ]; then
    print_info "모든 데이터베이스 백업 중..."
    
    # 전체 DB 크기 확인 (에러 처리 포함)
    DB_SIZE=$(docker exec ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${ROOT_PASSWORD}' -e \"SELECT COALESCE(ROUND(SUM(data_length + index_length) / 1024 / 1024, 2), 0) FROM information_schema.tables;\" -s 2>/dev/null" | tail -1)
    DB_SIZE=${DB_SIZE:-100}  # 기본값 설정
    if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE=100  # 숫자가 아닌 경우 기본값
    fi
    print_info "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
    
    # 모든 데이터베이스 백업 (진행률 표시)
    docker exec ${CONTAINER_NAME} bash -c "
        mariadb-dump -uroot -p'${ROOT_PASSWORD}' \
            --all-databases \
            --single-transaction \
            --extended-insert=FALSE \
            --default-character-set=${CHARSET} \
            --set-charset \
            --complete-insert \
            --routines \
            --triggers \
            --events \
            | \
            pv -N 'Dumping' | \
            gzip
    " > "$BACKUP_PATH/backup.sql.gz"
else
    print_info "데이터베이스 백업 중: ${TARGET_DB}"
    
    # 특정 DB 크기 확인 (에러 처리 포함)
    DB_SIZE=$(docker exec ${CONTAINER_NAME} bash -c "mariadb -uroot -p'${ROOT_PASSWORD}' -e \"SELECT COALESCE(ROUND(SUM(data_length + index_length) / 1024 / 1024, 2), 0) FROM information_schema.tables WHERE table_schema = '${TARGET_DB}';\" -s 2>/dev/null" | tail -1)
    DB_SIZE=${DB_SIZE:-50}  # 기본값 설정
    if [[ ! "$DB_SIZE" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE=50  # 숫자가 아닌 경우 기본값
    fi
    print_info "데이터베이스 크기: 약 ${DB_SIZE}MB (압축 전)"
    
    # 특정 데이터베이스 백업 (진행률 표시)
    docker exec ${CONTAINER_NAME} bash -c "
        mariadb-dump -uroot -p'${ROOT_PASSWORD}' \
            ${TARGET_DB} \
            --single-transaction \
            --extended-insert=FALSE \
            --default-character-set=${CHARSET} \
            --set-charset \
            --complete-insert \
            --routines \
            --triggers \
            --events \
            | \
            pv -N 'Dumping' | \
            gzip
    " > "$BACKUP_PATH/backup.sql.gz"
fi

# 백업 성공 여부 확인
if [ $? -eq 0 ] && [ -f "$BACKUP_PATH/backup.sql.gz" ]; then
    # 백업 파일 크기 확인
    BACKUP_SIZE=$(ls -lh "$BACKUP_PATH/backup.sql.gz" | awk '{print $5}')
    
    # 백업 정보 저장
    cat > "$BACKUP_PATH/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "database": "${TARGET_DB}",
    "backup_type": "${BACKUP_MODE}",
    "container": "${CONTAINER_NAME}",
    "mariadb_version": "${MARIADB_VERSION}",
    "backup_date": "$(date -Iseconds)",
    "file": "backup.sql.gz",
    "backup_size": "${BACKUP_SIZE}",
    "charset": "${CHARSET}",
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