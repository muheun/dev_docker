#!/bin/bash

# Oracle 백업 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Oracle 백업" "$SERVICE_DIR"

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# 기존 백업 목록 표시 함수
show_backup_list() {
    print_section "백업 목록"
    if [ -d "${BACKUP_DIR}" ]; then
        for dir in ${BACKUP_DIR}/*/; do
            if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ]; then
                dirname=$(basename "$dir")
                if [ -f "${dir}backup.dmp" ]; then
                    FILE_SIZE=$(ls -lh "${dir}backup.dmp" | awk '{print $5}')
                    SCHEMA=$(grep '"schema"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                    TYPE=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4)
                    
                    echo "  $dirname"
                    echo "    타입: $TYPE"
                    echo "    스키마: $SCHEMA"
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
TARGET_SCHEMA=""

# 파라미터 처리
case "$1" in
    --help|-h)
        echo -e "${GREEN}Oracle 백업 도구${NC}"
        echo ""
        echo "사용법: $0 [옵션] [스키마명]"
        echo ""
        echo -e "${BLUE}옵션:${NC}"
        echo "  list           백업 목록 보기"
        echo "  full           전체 데이터베이스 백업"
        echo "  [스키마명]      특정 스키마 백업"
        echo "  -h|--help      이 도움말 표시"
        echo ""
        echo -e "${BLUE}예제:${NC}"
        echo "  $0              # 대화형 모드"
        echo "  $0 list         # 백업 목록 보기"
        echo "  $0 full         # 전체 데이터베이스 백업"
        echo "  $0 ${APP_USER}        # 특정 스키마 백업"
        exit 0
        ;;
    list)
        show_backup_list
        exit 0
        ;;
    full)
        BACKUP_MODE="full"
        TARGET_SCHEMA="FULL_DATABASE"
        ;;
    "")
        # 대화형 모드
        print_info "대화형 백업 모드를 시작합니다."
        
        # Oracle 전용 백업 메뉴 구성
        menu_options=(
            "기본 스키마 백업 (${APP_USER})"
            "전체 데이터베이스 백업"
            "특정 스키마 백업"
            "백업 목록 보기"
        )
        
        select_menu_with_cancel "백업 타입 선택" "${menu_options[@]}"
        if [ $? -eq 255 ]; then  # 취소
            exit 0
        fi
        backup_choice=$SELECTED_MENU_INDEX
        
        case "$backup_choice" in
            0)  # 기본 스키마 백업
                BACKUP_MODE="schema"
                TARGET_SCHEMA="$APP_USER"
                ;;
            1)  # 전체 데이터베이스 백업
                BACKUP_MODE="full"
                TARGET_SCHEMA="FULL_DATABASE"
                ;;
            2)  # 특정 스키마 백업
                BACKUP_MODE="schema"
                read_input "백업할 스키마명" "$APP_USER" TARGET_SCHEMA
                ;;
            3)  # 백업 목록 보기
                show_backup_list
                exit 0
                ;;
        esac
        ;;
    *)
        BACKUP_MODE="schema"
        TARGET_SCHEMA=$1
        ;;
esac

# 스키마 백업인 경우 존재 여부 확인
if [ "$BACKUP_MODE" = "schema" ] && [ "$TARGET_SCHEMA" != "$APP_USER" ]; then
    print_info "스키마 존재 여부 확인 중: $TARGET_SCHEMA"
    SCHEMA_EXISTS=$(docker exec ${CONTAINER_NAME} bash -l -c "
        echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${TARGET_SCHEMA}');\" | \
        sqlplus -s sys/${SYS_PASSWORD}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba | \
        grep -i \"^${TARGET_SCHEMA}\" | head -1
    " 2>/dev/null)
    
    if [ -z "$SCHEMA_EXISTS" ]; then
        print_error "스키마 '${TARGET_SCHEMA}'가 존재하지 않습니다."
        print_info "사용 가능한 스키마를 확인하려면 다음 명령을 실행하세요:"
        print_info "  ./scripts/cli.sh sql sys oracle"
        print_info "  SQL> SELECT USERNAME FROM DBA_USERS WHERE USERNAME NOT LIKE '%SYS%' ORDER BY USERNAME;"
        exit 1
    fi
fi

# 타임스탬프 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# 백업 디렉토리 생성
BACKUP_PATH="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_SCHEMA}"
mkdir -p "$BACKUP_PATH"

print_section "백업 실행"
print_info "대상: ${TARGET_SCHEMA}"
print_info "백업 위치: $BACKUP_PATH"

# Oracle 버전 확인
ORACLE_VERSION=$(docker exec ${CONTAINER_NAME} bash -c "
    echo 'SELECT BANNER FROM V\$VERSION WHERE ROWNUM = 1;' | \
    sqlplus -s sys/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba | \
    grep 'Oracle' | head -1
" 2>/dev/null)

# 크기 측정 및 예상 시간 계산
print_info "백업 준비 중..."

if [ "$BACKUP_MODE" = "full" ]; then
    # 전체 데이터베이스 크기 측정
    DB_SIZE_MB=$(docker exec ${CONTAINER_NAME} bash -c "
        echo 'SELECT ROUND(SUM(BYTES)/(1024*1024), 2) FROM DBA_DATA_FILES;' | \
        sqlplus -s sys/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba | \
        grep -E '^[0-9]+' | head -1
    " 2>/dev/null)
    DB_SIZE_MB=${DB_SIZE_MB:-100}  # 기본값 설정
    if [[ ! "$DB_SIZE_MB" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        DB_SIZE_MB=100
    fi
    print_info "데이터베이스 크기: 약 ${DB_SIZE_MB}MB (압축 전)"
else
    # 스키마 크기 측정
    SCHEMA_SIZE_MB=$(docker exec ${CONTAINER_NAME} bash -c "
        echo \"SELECT ROUND(SUM(BYTES)/(1024*1024), 2) FROM DBA_SEGMENTS WHERE OWNER = UPPER('${TARGET_SCHEMA}');\" | \
        sqlplus -s sys/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba | \
        grep -E '^[0-9]+' | head -1
    " 2>/dev/null)
    SCHEMA_SIZE_MB=${SCHEMA_SIZE_MB:-50}  # 기본값 설정
    if [[ ! "$SCHEMA_SIZE_MB" =~ ^[0-9]+\.?[0-9]*$ ]]; then
        SCHEMA_SIZE_MB=50
    fi
    print_info "스키마 크기: 약 ${SCHEMA_SIZE_MB}MB (압축 전)"
fi

# 백업 실행 (Oracle 11g는 exp 사용)
if [ "$BACKUP_MODE" = "full" ]; then
    print_info "전체 데이터베이스 백업 중..."
    
    # 전체 백업 (exp 사용)
    docker exec ${CONTAINER_NAME} bash -l -c "exp system/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} \
        full=Y \
        file=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.dmp \
        log=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.log \
        compress=Y \
        consistent=Y \
        statistics=NONE"
else
    print_info "스키마 백업 중: ${TARGET_SCHEMA}"
    
    # 스키마 백업 (exp 사용)
    docker exec ${CONTAINER_NAME} bash -l -c "exp system/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} \
        owner=${TARGET_SCHEMA} \
        file=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.dmp \
        log=/dump/${TIMESTAMP}_${TARGET_SCHEMA}/backup.log \
        compress=Y \
        consistent=Y \
        statistics=NONE"
fi

# 백업 성공 여부 확인 (덤프 파일과 로그 내용 모두 검사)
BACKUP_SUCCESS=false
if [ -f "$BACKUP_PATH/backup.dmp" ] && [ -s "$BACKUP_PATH/backup.dmp" ]; then
    # 로그 파일에서 exp 성공 확인
    if [ -f "$BACKUP_PATH/backup.log" ] && grep -q "Export terminated successfully" "$BACKUP_PATH/backup.log"; then
        BACKUP_SUCCESS=true
    fi
fi

if [ "$BACKUP_SUCCESS" = true ]; then
    # 백업 파일 크기 확인
    BACKUP_SIZE=$(ls -lh "$BACKUP_PATH/backup.dmp" | awk '{print $5}')
    
    # 백업 정보 저장
    cat > "$BACKUP_PATH/backup_info.json" << EOF
{
    "timestamp": "${TIMESTAMP}",
    "schema": "${TARGET_SCHEMA}",
    "backup_type": "${BACKUP_MODE}",
    "container": "${CONTAINER_NAME}",
    "oracle_version": "${ORACLE_VERSION}",
    "backup_date": "$(date -Iseconds)",
    "dumpfile": "backup.dmp",
    "logfile": "backup.log",
    "backup_size": "${BACKUP_SIZE}",
    "characterset": "${ORACLE_CHARACTERSET}",
    "exp_compress": "Y"
}
EOF
    
    print_success "백업이 완료되었습니다!"
    print_info "백업 크기: $BACKUP_SIZE"
    print_info "로그 파일: $BACKUP_PATH/backup.log"
    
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
    
    # 상세한 에러 정보 표시
    if [ -f "$BACKUP_PATH/backup.log" ]; then
        print_section "로그 파일 내용 (마지막 10줄)"
        tail -10 "$BACKUP_PATH/backup.log" | sed 's/^/  /'
    fi
    
    print_info "로그 파일: $BACKUP_PATH/backup.log"
    
    # 로그 파일에서 ORA- 오류 찾기
    if [ -f "$BACKUP_PATH/backup.log" ]; then
        print_section "주요 오류"
        grep -i "ORA-" "$BACKUP_PATH/backup.log" | head -5 | sed 's/^/  /' || echo "  오류 내용을 찾을 수 없습니다."
    fi
    
    # 실패한 디렉토리는 디버깅을 위해 유지
    print_warning "디버깅을 위해 실패한 백업 디렉토리를 유지합니다."
    exit 1
fi