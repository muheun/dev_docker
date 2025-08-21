#!/bin/bash

# Tibero 백업 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Tibero 백업" "$SERVICE_DIR"

# 컨테이너 실행 확인
check_container "$CONTAINER_NAME"

# 기존 백업 목록 표시 함수
show_backup_list() {
    print_section "백업 목록"
    if [ -d "${BACKUP_DIR}" ]; then
        for dir in ${BACKUP_DIR}/*/; do
            if [ -d "$dir" ]; then
                dirname=$(basename "$dir")
                if [ -f "${dir}backup_info.json" ] && [ -f "${dir}backup.dat" ]; then
                    ACTUAL_SIZE=$(du -h "${dir}backup.dat" | cut -f1)
                    USERNAME=$(grep '"username"' "${dir}backup_info.json" | cut -d'"' -f4)
                    DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                    TYPE=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4)
                    CHARSET=$(grep '"character_set"' "${dir}backup_info.json" | cut -d'"' -f4)
                    
                    echo "  $dirname"
                    echo "    타입: $TYPE"
                    echo "    사용자: $USERNAME"
                    echo "    날짜: $DATE"
                    echo "    캐릭터셋: ${CHARSET:-N/A}"
                    echo "    크기: $ACTUAL_SIZE"
                    echo ""
                elif [ -f "${dir}backup.dat" ]; then
                    ACTUAL_SIZE=$(du -h "${dir}backup.dat" | cut -f1)
                    echo "  $dirname - $ACTUAL_SIZE"
                    echo ""
                else
                    echo "  $dirname - 백업 파일 없음"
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
TARGET_USER=""

# 파라미터 처리
case "$1" in
    --help|-h)
        echo -e "${GREEN}Tibero 백업 도구${NC}"
        echo ""
        echo "사용법: $0 [옵션] [사용자명]"
        echo ""
        echo -e "${BLUE}옵션:${NC}"
        echo "  list           백업 목록 보기"
        echo "  full           전체 데이터베이스 백업"
        echo "  [사용자명]    특정 사용자 백업"
        echo "  -h|--help      이 도움말 표시"
        echo ""
        echo -e "${BLUE}예제:${NC}"
        echo "  $0              # 대화형 모드"
        echo "  $0 list         # 백업 목록 보기"
        echo "  $0 full         # 전체 데이터베이스 백업"
        echo "  $0 ${USER}        # 특정 사용자 백업"
        exit 0
        ;;
    list)
        show_backup_list
        exit 0
        ;;
    full)
        BACKUP_MODE="full"
        TARGET_USER="FULL_DATABASE"
        ;;
    "")
        # 대화형 모드
        print_info "대화형 백업 모드를 시작합니다."
        
        # Tibero 전용 백업 메뉴 구성
        menu_options=(
            "기본 사용자 백업 (${USER})"
            "전체 데이터베이스 백업"
            "특정 사용자 백업"
            "백업 목록 보기"
        )
        
        select_menu_with_cancel "백업 타입 선택" "${menu_options[@]}"
        if [ $? -eq 255 ]; then  # 취소
            exit 0
        fi
        backup_choice=$SELECTED_MENU_INDEX
        
        case "$backup_choice" in
            0)  # 기본 사용자 백업
                BACKUP_MODE="user"
                TARGET_USER="$USER"
                ;;
            1)  # 전체 데이터베이스 백업
                BACKUP_MODE="full"
                TARGET_USER="FULL_DATABASE"
                ;;
            2)  # 특정 사용자 백업
                BACKUP_MODE="user"
                read_input "백업할 사용자명" "$USER" TARGET_USER
                ;;
            3)  # 백업 목록 보기
                show_backup_list
                exit 0
                ;;
        esac
        ;;
    *)
        BACKUP_MODE="user"
        TARGET_USER=$1
        ;;
esac

# 사용자 존재 여부 확인 (전체 백업이 아닌 경우)
if [ "$BACKUP_MODE" = "user" ] && [ "$TARGET_USER" != "$USER" ]; then
    print_info "사용자 존재 여부 확인 중: $TARGET_USER"
    USER_EXISTS=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "
        echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${TARGET_USER}');\" | \
        tbsql -s sys/tibero | \
        grep -i \"^${TARGET_USER}\" | head -1
    " 2>/dev/null)
    
    if [ -z "$USER_EXISTS" ]; then
        print_error "사용자 '${TARGET_USER}'가 존재하지 않습니다."
        print_info "사용 가능한 사용자를 확인하려면 다음 명령을 실행하세요:"
        print_info "  ./scripts/cli.sh sql sys tibero"
        print_info "  SQL> SELECT USERNAME FROM DBA_USERS WHERE USERNAME NOT LIKE '%SYS%' ORDER BY USERNAME;"
        exit 1
    fi
fi

# 패스워드 설정
if [ "$BACKUP_MODE" = "full" ]; then
    # 전체 백업은 sys 사용자 사용
    USERNAME="sys"
    USER_PASSWORD="tibero"
elif [ "$TARGET_USER" = "$USER" ]; then
    # .env의 사용자인 경우 .env의 패스워드 사용
    USERNAME="$TARGET_USER"
    USER_PASSWORD="$PASSWORD"
else
    # 다른 사용자인 경우 패스워드 입력
    USERNAME="$TARGET_USER"
    print_info "사용자 $USERNAME의 패스워드를 입력하세요:"
    read_input "패스워드" "" USER_PASSWORD "true"
fi

# 타임스탬프 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# 백업 디렉토리 생성
BACKUP_PATH="${BACKUP_DIR}/${TIMESTAMP}_${TARGET_USER}"
mkdir -p "$BACKUP_PATH"

print_section "백업 실행"
print_info "대상: ${TARGET_USER}"
print_info "백업 위치: $BACKUP_PATH"

# 1. 바이너리 백업 (dat 파일)
print_info "1. 바이너리 백업 중..."

# 백업 폴더명에서 타임스탬프 추출
BACKUP_TIMESTAMP=$(basename "$BACKUP_PATH")

# tbexport 실행 (고유한 파일명 사용)
if [ "$BACKUP_MODE" = "full" ]; then
    # 전체 데이터베이스 백업
    docker exec -u root ${CONTAINER_NAME} su - tibero -c "
        tbexport username=${USERNAME} password=${USER_PASSWORD} sid=${SID} \
        file=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.dat \
        log=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.log \
        FULL=Y
    "
else
    # 사용자 백업
    docker exec -u root ${CONTAINER_NAME} su - tibero -c "
        tbexport username=${USERNAME} password=${USER_PASSWORD} sid=${SID} \
        file=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.dat \
        log=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.log \
        USER=${TARGET_USER}
    "
fi

if [ $? -eq 0 ]; then
    # 백업 파일을 올바른 위치로 이동
    mv "${SERVICE_DIR}/dump/backup_${BACKUP_TIMESTAMP}.dat" "$BACKUP_PATH/backup.dat"
    mv "${SERVICE_DIR}/dump/backup_${BACKUP_TIMESTAMP}.log" "$BACKUP_PATH/backup.log"
    
    print_success "바이너리 백업 완료"
else
    print_error "바이너리 백업 실패"
    
    # 로그 내용 표시
    if [ -f "${SERVICE_DIR}/dump/backup_${BACKUP_TIMESTAMP}.log" ]; then
        print_section "로그 내용 (마지막 20줄)"
        tail -20 "${SERVICE_DIR}/dump/backup_${BACKUP_TIMESTAMP}.log" | sed 's/^/  /'
    fi
    exit 1
fi

# 2. 백업 정보 파일 생성
print_info "2. 백업 정보 생성 중..."

# 백업 파일 크기 확인
BACKUP_SIZE=$(du -h "$BACKUP_PATH/backup.dat" 2>/dev/null | cut -f1 || echo "N/A")

# 현재 데이터베이스 캐릭터셋 확인
DB_CHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')
DB_NCHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_NCHAR_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')

# backup.log에서 export 캐릭터셋 확인
EXPORT_CHARSET=$(grep "Export character set:" "$BACKUP_PATH/backup.log" 2>/dev/null | cut -d: -f2 | tr -d ' ' | tr -d '-' || echo "$DB_CHARSET")
EXPORT_NCHARSET=$(grep "Export national character set:" "$BACKUP_PATH/backup.log" 2>/dev/null | cut -d: -f2 | tr -d ' ' | tr -d '-' || echo "$DB_NCHARSET")

cat > "$BACKUP_PATH/backup_info.json" << EOF
{
  "timestamp": "${TIMESTAMP}",
  "backup_date": "$(date -Iseconds)",
  "username": "${TARGET_USER}",
  "backup_type": "${BACKUP_MODE}",
  "container": "${CONTAINER_NAME}",
  "tibero_version": "7.2.3",
  "backup_dir": "${BACKUP_PATH}",
  "backup_size": "${BACKUP_SIZE}",
  "character_set": "${EXPORT_CHARSET}",
  "national_character_set": "${EXPORT_NCHARSET}",
  "source_db_charset": "${DB_CHARSET}",
  "source_db_ncharset": "${DB_NCHARSET}",
  "files": {
    "binary": "backup.dat",
    "log": "backup.log"
  }
}
EOF

# 백업 개수 제한 (최대 7개 유지)
print_info "백업 정리 중 (최대 7개 유지)..."
BACKUP_COUNT=$(ls -1d "${BACKUP_DIR}"/*/ 2>/dev/null | wc -l)
if [ "$BACKUP_COUNT" -gt 7 ]; then
    DELETE_COUNT=$((BACKUP_COUNT - 7))
    print_info "오래된 백업 ${DELETE_COUNT}개를 삭제합니다..."
    ls -1dt "${BACKUP_DIR}"/*/ | tail -n "$DELETE_COUNT" | xargs rm -rf
fi

print_success "백업이 완료되었습니다!"
print_info "백업 크기: ${BACKUP_SIZE}"

print_section "백업 완료"
print_info "백업 위치: $BACKUP_PATH"
print_info "백업 내용:"
ls -la "$BACKUP_PATH/" | sed 's/^/  /'