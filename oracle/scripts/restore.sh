#!/bin/bash

# Oracle 복원 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
source "$PROJECT_ROOT/scripts/common.sh"

# 스크립트 초기화
init_script "Oracle 복원" "$SERVICE_DIR"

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
        echo -e "${GREEN}Oracle 복원 도구${NC}"
        echo ""
        echo "사용법: $0 [옵션] [백업 경로]"
        echo ""
        echo -e "${BLUE}옵션:${NC}"
        echo "  list                백업 목록 보기"
        echo "  [백업 경로]         특정 백업에서 복원"
        echo "  -h|--help           이 도움말 표시"
        echo ""
        echo -e "${BLUE}예제:${NC}"
        echo "  $0                              # 대화형 백업 선택"
        echo "  $0 list                         # 백업 목록 보기"
        echo "  $0 20240101_120000_devuser      # 특정 백업 복원"
        echo "  $0 /path/to/backup.dmp          # 외부 파일 복원"
        exit 0
        ;;
    list)
        print_section "백업 목록"
        if [ -d "${BACKUP_DIR}" ]; then
            for dir in ${BACKUP_DIR}/*/; do
                if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ] && [ -f "${dir}backup.dmp" ]; then
                    dirname=$(basename "$dir")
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
            done 2>/dev/null || echo "  백업이 없습니다."
        else
            echo "  백업 디렉토리가 없습니다."
        fi
        exit 0
        ;;
    "")
        # 대화형 모드
        print_info "대화형 복원 모드를 시작합니다."
        
        select_backup "$BACKUP_DIR" "Oracle" "backup.dmp"
        if [ $? -ne 0 ]; then
            exit 0
        fi
        BACKUP_SOURCE="$SELECTED_BACKUP"
        ;;
    *)
        BACKUP_SOURCE=$1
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
    
    BACKUP_FILE="${BACKUP_PATH}/backup.dmp"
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
if [ -n "$BACKUP_INFO" ] && [ -f "$BACKUP_INFO" ]; then
    print_section "백업 정보"
    SCHEMA=$(grep '"schema"' "$BACKUP_INFO" | cut -d'"' -f4 | head -1)
    TYPE=$(grep '"backup_type"' "$BACKUP_INFO" | cut -d'"' -f4 | head -1)
    DATE=$(grep '"backup_date"' "$BACKUP_INFO" | cut -d'"' -f4 | head -1)
    print_info "스키마: $SCHEMA"
    print_info "타입: $TYPE" 
    print_info "날짜: $DATE"
fi

# 사용자 확인
if ! confirm "복원을 진행하시겠습니까? (기존 데이터가 덮어쓰기 될 수 있습니다)" "N"; then
    print_info "복원이 취소되었습니다."
    exit 0
fi

# 타임스탬프 생성 (로그용)
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

print_section "복원 준비"
print_info "복원 준비 중..."

# 외부 파일인 경우 컨테이너로 복사
if [ "$EXTERNAL_FILE" = true ]; then
    print_info "백업 파일을 컨테이너로 복사 중..."
    RESTORE_DIR="/dump/restore_${TIMESTAMP}"
    docker exec ${CONTAINER_NAME} mkdir -p "$RESTORE_DIR"
    docker cp "$BACKUP_FILE" "${CONTAINER_NAME}:${RESTORE_DIR}/backup.dmp"
    CONTAINER_BACKUP_FILE="${RESTORE_DIR}/backup.dmp"
else
    # 내부 백업인 경우 경로 확인
    CONTAINER_BACKUP_FILE="/dump/$BACKUP_NAME/backup.dmp"
fi

# 복원 옵션 결정
if [ "$TYPE" = "full" ]; then
    print_info "전체 데이터베이스 복원 모드"
    IMP_OPTIONS="full=Y ignore=Y"
else
    # 스키마 복원
    if [ -n "$SCHEMA" ]; then
        print_info "스키마 복원 모드: $SCHEMA"
        
        # 스키마가 이미 존재하는지 확인
        print_info "스키마 존재 여부 확인 중..."
        SCHEMA_EXISTS=$(docker exec ${CONTAINER_NAME} bash -l -c "
            echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${SCHEMA}');\" | \
            sqlplus -s sys/${SYS_PASSWORD}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba | \
            grep -i \"^${SCHEMA}\" | head -1
        " 2>/dev/null)
        
        if [ -n "$SCHEMA_EXISTS" ]; then
            print_warning "기존 스키마가 존재합니다. 기존 객체를 정리합니다..."
            
            # 기존 테이블 정리 (CASCADE로 모든 종속 객체도 삭제)
            print_info "기존 스키마 객체 삭제 중..."
            docker exec ${CONTAINER_NAME} bash -l -c "
                sqlplus -s ${SCHEMA}/${APP_PASSWORD}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} <<EOF
                -- 모든 테이블 삭제
                BEGIN
                    FOR cur_rec IN (SELECT object_name, object_type
                                  FROM user_objects 
                                  WHERE object_type IN ('TABLE','VIEW','SEQUENCE','PROCEDURE','FUNCTION','PACKAGE','TYPE','TRIGGER')
                                  ORDER BY CASE object_type 
                                          WHEN 'TABLE' THEN 1
                                          WHEN 'VIEW' THEN 2
                                          WHEN 'PROCEDURE' THEN 3
                                          WHEN 'FUNCTION' THEN 4
                                          WHEN 'PACKAGE' THEN 5
                                          WHEN 'TYPE' THEN 6
                                          WHEN 'TRIGGER' THEN 7
                                          WHEN 'SEQUENCE' THEN 8
                                          END)
                    LOOP
                        BEGIN
                            IF cur_rec.object_type = 'TABLE' THEN
                                EXECUTE IMMEDIATE 'DROP TABLE ' || cur_rec.object_name || ' CASCADE CONSTRAINTS';
                            ELSIF cur_rec.object_type = 'SEQUENCE' THEN
                                EXECUTE IMMEDIATE 'DROP SEQUENCE ' || cur_rec.object_name;
                            ELSIF cur_rec.object_type = 'VIEW' THEN
                                EXECUTE IMMEDIATE 'DROP VIEW ' || cur_rec.object_name;
                            ELSIF cur_rec.object_type IN ('PROCEDURE','FUNCTION','PACKAGE','TYPE','TRIGGER') THEN
                                EXECUTE IMMEDIATE 'DROP ' || cur_rec.object_type || ' ' || cur_rec.object_name;
                            END IF;
                        EXCEPTION
                            WHEN OTHERS THEN
                                NULL; -- 무시하고 계속
                        END;
                    END LOOP;
                END;
                /
                EXIT;
EOF
            " 2>/dev/null || true
            
            IMP_OPTIONS="fromuser=${SCHEMA} touser=${SCHEMA}"
        else
            print_info "새로운 스키마를 생성합니다..."
            # 스키마 사용자 생성
            docker exec ${CONTAINER_NAME} bash -l -c "
                sqlplus -s sys/${SYS_PASSWORD}@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba <<EOF
                CREATE USER ${SCHEMA} IDENTIFIED BY ${APP_PASSWORD}
                DEFAULT TABLESPACE USERS
                TEMPORARY TABLESPACE TEMP
                QUOTA UNLIMITED ON USERS;
                
                GRANT CONNECT, RESOURCE TO ${SCHEMA};
                GRANT CREATE VIEW, CREATE PROCEDURE, CREATE SEQUENCE TO ${SCHEMA};
                EXIT;
EOF
            "
            IMP_OPTIONS="fromuser=${SCHEMA} touser=${SCHEMA}"
        fi
    else
        # 스키마 정보가 없는 경우 (외부 파일)
        print_info "전체 덤프 파일 복원 모드"
        IMP_OPTIONS="full=Y ignore=Y"
    fi
fi

# 복원 실행
print_section "복원 실행"

# 로그 파일 경로
if [ "$EXTERNAL_FILE" = true ]; then
    LOG_FILE="${RESTORE_DIR}/restore_${TIMESTAMP}.log"
else
    LOG_FILE="/dump/$BACKUP_NAME/restore_${TIMESTAMP}.log"
fi

# imp 실행 (Oracle 11g)
print_info "imp 실행 중..."
BACKUP_SIZE=$(docker exec ${CONTAINER_NAME} ls -lh "$CONTAINER_BACKUP_FILE" | awk '{print $5}')
print_info "백업 파일 크기: $BACKUP_SIZE"

docker exec ${CONTAINER_NAME} bash -l -c "imp system/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} \
    file=${CONTAINER_BACKUP_FILE} \
    log=${LOG_FILE} \
    ${IMP_OPTIONS}"

# 복원 결과 확인 (imp 로그 파일 내용으로 판단)
IMPORT_STATUS="실패"
if docker exec ${CONTAINER_NAME} [ -f "$LOG_FILE" ]; then
    # 로그에서 성공/실패 판단
    if docker exec ${CONTAINER_NAME} grep -q "Import terminated successfully" "$LOG_FILE"; then
        IMPORT_STATUS="성공"
    fi
fi

if [ "$IMPORT_STATUS" = "성공" ]; then
    print_success "복원이 완료되었습니다!"
    print_info "로그 파일: ${LOG_FILE}"
    
    # 외부 파일 정리
    if [ "$EXTERNAL_FILE" = true ]; then
        print_info "임시 파일 정리 중..."
        docker exec ${CONTAINER_NAME} rm -rf "$RESTORE_DIR"
    fi
    
    # 복원된 객체 확인
    if [ -n "$SCHEMA" ] && [ "$TYPE" != "full" ]; then
        print_section "복원된 스키마 정보"
        
        # 복원된 테이블 수 확인
        TABLE_COUNT=$(docker exec ${CONTAINER_NAME} bash -l -c "
            echo \"SELECT COUNT(*) FROM DBA_TABLES WHERE OWNER = UPPER('${SCHEMA}');\" | \
            sqlplus -s sys/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba | \
            grep -E '^[0-9]+$' | head -1
        " 2>/dev/null)
        
        if [ -n "$TABLE_COUNT" ]; then
            print_info "복원된 테이블 수: ${TABLE_COUNT}개"
            
            if [ "$TABLE_COUNT" -gt 0 ] && [ "$TABLE_COUNT" -le 20 ]; then
                print_info "테이블 목록:"
                docker exec ${CONTAINER_NAME} bash -l -c "
                    echo \"SELECT TABLE_NAME FROM DBA_TABLES WHERE OWNER = UPPER('${SCHEMA}') ORDER BY TABLE_NAME;\" | \
                    sqlplus -s sys/oracle@${ORACLE_HOST}:${ORACLE_PORT}/${ORACLE_SERVICE_NAME} as sysdba
                " | grep -v '^$' | head -20 | sed 's/^/  /'
            fi
        fi
    fi
else
    print_error "복원 실패"
    
    # 상세한 에러 정보 표시
    if docker exec ${CONTAINER_NAME} [ -f "$LOG_FILE" ]; then
        print_section "로그 파일 내용 (마지막 20줄)"
        docker exec ${CONTAINER_NAME} tail -20 "$LOG_FILE" | sed 's/^/  /'
    fi
    
    print_info "로그 파일: ${LOG_FILE}"
    
    # 임시 파일 정리
    if [ "$EXTERNAL_FILE" = true ]; then
        docker exec ${CONTAINER_NAME} rm -rf "$RESTORE_DIR" 2>/dev/null || true
    fi
    
    exit 1
fi

