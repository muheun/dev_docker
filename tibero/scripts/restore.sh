#!/bin/bash

# Tibero 복원 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화
init_script "Tibero 복원" "$SERVICE_DIR"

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
        echo -e "${GREEN}Tibero 복원 도구${NC}"
        echo ""
        echo "사용법: $0 [옵션] [백업 경로] [복원 모드]"
        echo ""
        echo -e "${BLUE}옵션:${NC}"
        echo "  list                백업 목록 보기"
        echo "  [백업 경로]         특정 백업에서 복원"
        echo "  -h|--help           이 도움말 표시"
        echo ""
        echo -e "${BLUE}복원 모드:${NC}"
        echo "  full                전체 복원 (동일 사용자)"
        echo "  remap               사용자 재매핑 복원"
        echo ""
        echo -e "${BLUE}예제:${NC}"
        echo "  $0                              # 대화형 백업 선택"
        echo "  $0 list                         # 백업 목록 보기"
        echo "  $0 20241230_010203_devuser      # 전체 복원"
        echo "  $0 20241230_010203_devuser remap # 사용자 재매핑"
        exit 0
        ;;
    list)
        print_section "백업 목록"
        if [ -d "${BACKUP_DIR}" ]; then
            for dir in ${BACKUP_DIR}/*/; do
                if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ] && [ -f "${dir}backup.dat" ]; then
                    dirname=$(basename "$dir")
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
        
        select_backup "$BACKUP_DIR" "Tibero" "backup.dat"
        if [ $? -ne 0 ]; then
            exit 0
        fi
        BACKUP_SOURCE="$SELECTED_BACKUP"
        
        # 복원 모드 선택
        print_section "복원 모드 선택"
        echo "1) 전체 복원 (동일 사용자로 복원)"
        echo "2) 사용자 재매핑 (다른 사용자로 복원)"
        echo "0) 취소"
        echo ""
        
        read_input "복원 모드" "1" RESTORE_CHOICE
        
        case "$RESTORE_CHOICE" in
            1)
                RESTORE_MODE="full"
                ;;
            2)
                RESTORE_MODE="remap"
                ;;
            0|"")
                print_info "복원이 취소되었습니다."
                exit 0
                ;;
            *)
                print_error "잘못된 선택입니다."
                exit 1
                ;;
        esac
        ;;
    *)
        BACKUP_SOURCE=$1
        RESTORE_MODE=${2:-full}
        ;;
esac

# 백업 소스 확인
if [ -d "$BACKUP_SOURCE" ] || [ -d "${BACKUP_DIR}/$(basename "$BACKUP_SOURCE")" ]; then
    # 내부 백업 디렉토리인 경우
    if [ -d "$BACKUP_SOURCE" ]; then
        BACKUP_PATH="$BACKUP_SOURCE"
    else
        BACKUP_PATH="${BACKUP_DIR}/$(basename "$BACKUP_SOURCE")"
    fi
    
    BACKUP_FILE="${BACKUP_PATH}/backup.dat"
    BACKUP_INFO="${BACKUP_PATH}/backup_info.json"
    
    if [ ! -f "$BACKUP_FILE" ]; then
        print_error "백업 파일이 없습니다: $BACKUP_FILE"
        exit 1
    fi
    
    BACKUP_NAME=$(basename "$BACKUP_PATH")
    print_info "백업에서 복원: $BACKUP_NAME"
else
    print_error "백업을 찾을 수 없습니다: $BACKUP_SOURCE"
    print_info ""
    print_info "사용 가능한 백업 목록을 보려면: $0 list"
    exit 1
fi

# 백업 정보 표시
if [ -f "$BACKUP_INFO" ]; then
    print_section "백업 정보"
    BACKUP_USER=$(grep '"username"' "$BACKUP_INFO" | cut -d'"' -f4)
    TYPE=$(grep '"backup_type"' "$BACKUP_INFO" | cut -d'"' -f4)
    DATE=$(grep '"backup_date"' "$BACKUP_INFO" | cut -d'"' -f4)
    BACKUP_CHARSET=$(grep '"character_set"' "$BACKUP_INFO" | cut -d'"' -f4)
    print_info "사용자: $BACKUP_USER"
    print_info "타입: $TYPE"
    print_info "날짜: $DATE"
    if [ -n "$BACKUP_CHARSET" ]; then
        print_info "캐릭터셋: $BACKUP_CHARSET"
    fi
fi

# 현재 데이터베이스 캐릭터셋 확인
print_info "현재 데이터베이스 캐릭터셋 확인 중..."
CURRENT_CHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')
if [ -n "$CURRENT_CHARSET" ]; then
    print_info "현재 데이터베이스 캐릭터셋: $CURRENT_CHARSET"
fi

# 백업 파일 크기 확인
FILE_SIZE=$(stat -c%s "$BACKUP_FILE" 2>/dev/null || stat -f%z "$BACKUP_FILE" 2>/dev/null)
FILE_SIZE_MB=$(awk "BEGIN {printf \"%.2f\", $FILE_SIZE / 1048576}")

if [ "$FILE_SIZE_MB" = "0.00" ]; then
    print_warning "백업 파일 크기가 0입니다!"
    if ! confirm "계속하시겠습니까?" "N"; then
        print_info "복원이 취소되었습니다."
        exit 0
    fi
else
    print_info "백업 파일 크기: ${FILE_SIZE_MB}MB"
fi

# 복원 모드별 처리
case "$RESTORE_MODE" in
    remap)
        print_section "사용자 재매핑 복원"
        
        # 원본 사용자와 대상 사용자 설정
        if [ -n "$BACKUP_USER" ]; then
            FROM_USER="$BACKUP_USER"
            print_info "원본 사용자: $FROM_USER"
        else
            read_input "원본 사용자명" "$USER" FROM_USER
        fi
        
        read_input "대상 사용자명" "$USER" TO_USER
        
        # 대상 사용자 존재 확인
        print_info "대상 사용자 존재 여부 확인 중: $TO_USER"
        USER_EXISTS=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "
            echo \\\"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${TO_USER}');\\\" | \
            tbsql -s sys/tibero | \
            grep -i \\\"^${TO_USER}\\\" | head -1
        " 2>/dev/null)
        
        if [ -z "$USER_EXISTS" ]; then
            print_error "대상 사용자 '${TO_USER}'가 존재하지 않습니다."
            print_info "사용자를 먼저 생성하세요."
            exit 1
        fi
        
        # 대상 사용자 패스워드 입력
        read_input "대상 사용자 $TO_USER의 패스워드" "$PASSWORD" TO_PASSWORD "true"
        
        print_info "복원 모드: 사용자 재매핑 ($FROM_USER → $TO_USER)"
        ;;
    
    full|*)
        print_section "전체 복원"
        
        # 복원 사용자 설정
        if [ -n "$BACKUP_USER" ]; then
            RESTORE_USER="$BACKUP_USER"
            print_info "복원 사용자: $RESTORE_USER"
            
            # 사용자 패스워드 설정
            if [ "$RESTORE_USER" = "$USER" ]; then
                RESTORE_PASSWORD="$PASSWORD"
            else
                read_input "사용자 $RESTORE_USER의 패스워드" "$PASSWORD" RESTORE_PASSWORD "true"
            fi
        else
            read_input "복원할 사용자명" "$USER" RESTORE_USER
            read_input "사용자 $RESTORE_USER의 패스워드" "$PASSWORD" RESTORE_PASSWORD "true"
        fi
        
        print_info "복원 모드: 전체 복원"
        ;;
esac

# 복원 확인
print_warning "이 작업은 기존 데이터를 덮어쓸 수 있습니다!"
if ! confirm "복원을 진행하시겠습니까?" "N"; then
    print_info "복원이 취소되었습니다."
    exit 0
fi

# 복원 실행
print_section "복원 실행"

# 로그 파일명 생성
LOG_FILE="restore_$(date +%Y%m%d_%H%M%S).log"
LOG_PATH="${BACKUP_PATH}/${LOG_FILE}"

# 복원 실행
case "$RESTORE_MODE" in
    remap)
        print_info "사용자 재매핑 복원 실행 중..."
        print_info "원본: $FROM_USER → 대상: $TO_USER"
        
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "
            tbimport username=${TO_USER} password=${TO_PASSWORD} sid=${SID} \
            file=/opt/tibero/dump/$BACKUP_NAME/backup.dat \
            log=/opt/tibero/dump/$BACKUP_NAME/${LOG_FILE} \
            fromuser=${FROM_USER} touser=${TO_USER} \
            ignore=y
        "
        ;;
    
    full|*)
        print_info "전체 복원 실행 중..."
        print_info "사용자: $RESTORE_USER"
        
        docker exec -u root ${CONTAINER_NAME} su - tibero -c "
            tbimport username=${RESTORE_USER} password=${RESTORE_PASSWORD} sid=${SID} \
            file=/opt/tibero/dump/$BACKUP_NAME/backup.dat \
            log=/opt/tibero/dump/$BACKUP_NAME/${LOG_FILE} \
            USER=${RESTORE_USER} \
            ignore=y
        "
        ;;
esac

# 복원 결과 확인
if [ $? -eq 0 ]; then
    print_success "복원이 완료되었습니다!"
    print_info "로그 파일: $LOG_PATH"
    
    # 복원된 객체 수 확인 (가능한 경우)
    case "$RESTORE_MODE" in
        remap)
            # 재매핑된 사용자의 테이블 수 확인
            TABLE_COUNT=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "
                echo \\\"SELECT COUNT(*) FROM DBA_TABLES WHERE OWNER = UPPER('${TO_USER}');\\\" | \
                tbsql -s sys/tibero | \
                grep -E '^[0-9]+$' | head -1
            " 2>/dev/null)
            if [ -n "$TABLE_COUNT" ]; then
                print_info "복원된 테이블 수: ${TABLE_COUNT}개 (사용자: $TO_USER)"
            fi
            ;;
        full|*)
            # 원본 사용자의 테이블 수 확인
            TABLE_COUNT=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "
                echo \\\"SELECT COUNT(*) FROM DBA_TABLES WHERE OWNER = UPPER('${RESTORE_USER}');\\\" | \
                tbsql -s sys/tibero | \
                grep -E '^[0-9]+$' | head -1
            " 2>/dev/null)
            if [ -n "$TABLE_COUNT" ]; then
                print_info "복원된 테이블 수: ${TABLE_COUNT}개 (사용자: $RESTORE_USER)"
            fi
            ;;
    esac
else
    print_error "복원 중 오류가 발생했습니다."
    
    # 로그 파일 내용 표시
    if [ -f "$LOG_PATH" ]; then
        print_section "로그 파일 내용 (마지막 20줄)"
        tail -20 "$LOG_PATH" | sed 's/^/  /'
        print_info "전체 로그: $LOG_PATH"
    fi
    
    exit 1
fi

