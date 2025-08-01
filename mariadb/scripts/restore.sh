#!/bin/bash

# MariaDB 복원 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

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

# 사용법 표시
show_usage() {
    echo -e "${GREEN}MariaDB 복원 도구${NC}"
    echo ""
    echo "사용법: $0 [옵션] [백업_폴더] [타겟_데이터베이스]"
    echo ""
    echo -e "${BLUE}옵션:${NC}"
    echo "  [백업_폴더]         특정 백업 폴더로 직접 복원"
    echo "  [파일_경로]          외부 백업 파일 복원 (파일이 존재하는 경우)"
    echo "  -h|--help            이 도움말 표시"
    echo ""
    echo -e "${BLUE}예제:${NC}"
    echo "  $0                             # 대화형 모드로 복원"
    echo "  $0 20241230_010203_devdb       # 특정 백업 폴더 복원"
    echo "  $0 /path/backup.sql.gz         # 외부 파일 복원"
}

# 백업 목록 표시
show_backups() {
    echo -e "${GREEN}사용 가능한 백업:${NC}"
    echo ""
    
    if [ ! -d "${BACKUP_DIR}" ]; then
        echo -e "${RED}백업 디렉토리가 없습니다.${NC}"
        return 1
    fi
    
    # 백업 목록 배열
    BACKUP_LIST=()
    i=1
    
    for dir in $(ls -1d "${BACKUP_DIR}"/*/ 2>/dev/null | sort -r); do
        if [ -f "${dir}backup_info.json" ] && [ -f "${dir}backup.sql.gz" ]; then
            dirname=$(basename "$dir")
            
            # 백업 정보 읽기
            DATABASE=$(grep '"database"' "${dir}backup_info.json" | cut -d'"' -f4)
            DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
            BACKUP_TYPE=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4)
            FILE_SIZE=$(ls -lh "${dir}backup.sql.gz" | awk '{print $5}')
            
            echo "  $i) $dirname"
            echo "     데이터베이스: $DATABASE"
            echo "     백업 유형: ${BACKUP_TYPE:-single}"
            echo "     날짜: $DATE"
            echo "     크기: $FILE_SIZE"
            echo ""
            
            BACKUP_LIST+=("$dirname")
            i=$((i + 1))
        fi
    done
    
    if [ ${#BACKUP_LIST[@]} -eq 0 ]; then
        echo -e "${RED}백업이 없습니다.${NC}"
        return 1
    fi
    
    return 0
}

# 외부 파일 복원
restore_external_file() {
    local FILE_PATH=$1
    local TARGET_DB=$2
    
    if [ ! -f "$FILE_PATH" ]; then
        echo -e "${RED}오류: 파일을 찾을 수 없습니다: $FILE_PATH${NC}"
        exit 1
    fi
    
    echo -e "${GREEN}외부 백업 파일 복원${NC}"
    echo "파일: $FILE_PATH"
    echo "대상 데이터베이스: ${TARGET_DB:-자동 감지}"
    echo ""
    
    # 파일 형식 확인
    local IS_GZIP=false
    if [[ "$FILE_PATH" == *.gz ]] || file "$FILE_PATH" | grep -q "gzip"; then
        IS_GZIP=true
    fi
    
    # 대상 데이터베이스 확인
    if [ -z "$TARGET_DB" ]; then
        if [ "$IS_GZIP" = true ]; then
            # gzip 파일에서 데이터베이스 이름 추출 시도
            TARGET_DB=$(zcat "$FILE_PATH" | head -100 | grep -oP "CREATE DATABASE.*\`\K[^\`]+" | head -1)
        else
            TARGET_DB=$(head -100 "$FILE_PATH" | grep -oP "CREATE DATABASE.*\`\K[^\`]+" | head -1)
        fi
        
        if [ -z "$TARGET_DB" ]; then
            read -p "대상 데이터베이스 이름을 입력하세요: " TARGET_DB
            if [ -z "$TARGET_DB" ]; then
                echo -e "${RED}데이터베이스 이름이 필요합니다.${NC}"
                exit 1
            fi
        else
            echo -e "${BLUE}감지된 데이터베이스: $TARGET_DB${NC}"
        fi
    fi
    
    # 데이터베이스 존재 확인
    DB_EXISTS=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SHOW DATABASES LIKE '${TARGET_DB}';" -s 2>/dev/null)
    if [ -z "$DB_EXISTS" ]; then
        echo -e "${YELLOW}데이터베이스 '${TARGET_DB}'가 존재하지 않습니다.${NC}"
        read -p "생성하시겠습니까? (y/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "CREATE DATABASE IF NOT EXISTS \`${TARGET_DB}\` DEFAULT CHARACTER SET ${CHARSET} COLLATE ${COLLATION};"
            echo -e "${GREEN}✓ 데이터베이스가 생성되었습니다.${NC}"
        else
            echo "복원이 취소되었습니다."
            exit 0
        fi
    fi
    
    # 파일을 컨테이너로 복사
    TEMP_DIR="/tmp/restore_$(date +%s)"
    docker exec ${CONTAINER_NAME} mkdir -p $TEMP_DIR
    docker cp "$FILE_PATH" ${CONTAINER_NAME}:$TEMP_DIR/restore.sql$([ "$IS_GZIP" = true ] && echo ".gz" || echo "")
    
    # 복원 실행
    echo -e "${YELLOW}복원 중... (DEFINER 자동 제거)${NC}"
    
    if [ "$IS_GZIP" = true ]; then
        docker exec ${CONTAINER_NAME} bash -c "
            cd $TEMP_DIR
            pv restore.sql.gz | zcat | sed 's/DEFINER=[^*]*\*/\*/g' | mariadb -uroot -p'${ROOT_PASSWORD}' ${TARGET_DB}
        "
    else
        docker exec ${CONTAINER_NAME} bash -c "
            cd $TEMP_DIR
            pv restore.sql | sed 's/DEFINER=[^*]*\*/\*/g' | mariadb -uroot -p'${ROOT_PASSWORD}' ${TARGET_DB}
        "
    fi
    
    # 임시 파일 정리
    docker exec ${CONTAINER_NAME} rm -rf $TEMP_DIR
    
    if [ $? -eq 0 ]; then
        echo ""
        echo -e "${GREEN}✓ 복원이 완료되었습니다!${NC}"
        
        # 테이블 수 확인
        TABLE_COUNT=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${TARGET_DB}';" -s 2>/dev/null)
        echo "복원된 테이블 수: $TABLE_COUNT"
    else
        echo -e "${RED}✗ 복원 중 오류가 발생했습니다.${NC}"
        exit 1
    fi
}

# 백업 복원
restore_backup() {
    local BACKUP_NAME=$1
    local BACKUP_PATH="${BACKUP_DIR}/${BACKUP_NAME}"
    
    if [ ! -d "$BACKUP_PATH" ]; then
        echo -e "${RED}오류: 백업을 찾을 수 없습니다: $BACKUP_NAME${NC}"
        exit 1
    fi
    
    if [ ! -f "${BACKUP_PATH}/backup.sql.gz" ]; then
        echo -e "${RED}오류: 백업 파일이 없습니다: ${BACKUP_PATH}/backup.sql.gz${NC}"
        exit 1
    fi
    
    # 백업 정보 읽기
    if [ -f "${BACKUP_PATH}/backup_info.json" ]; then
        echo -e "${BLUE}백업 정보:${NC}"
        echo "========================"
        cat "${BACKUP_PATH}/backup_info.json" | python3 -m json.tool 2>/dev/null || cat "${BACKUP_PATH}/backup_info.json"
        echo "========================"
        echo ""
        
        BACKUP_DB=$(grep '"database"' "${BACKUP_PATH}/backup_info.json" | cut -d'"' -f4)
        BACKUP_TYPE=$(grep '"backup_type"' "${BACKUP_PATH}/backup_info.json" | cut -d'"' -f4)
    fi
    
    # 복원 대상 결정
    if [ "$BACKUP_TYPE" = "all" ]; then
        echo -e "${YELLOW}경고: 모든 데이터베이스를 복원합니다!${NC}"
        echo "기존의 모든 데이터베이스가 덮어씌워집니다."
        read -p "계속하시겠습니까? (yes/no): " CONFIRM
        if [ "$CONFIRM" != "yes" ]; then
            echo "복원이 취소되었습니다."
            exit 0
        fi
        TARGET_DB=""
    else
        read -p "복원할 데이터베이스 이름 (기본: ${BACKUP_DB}): " TARGET_DB
        TARGET_DB="${TARGET_DB:-$BACKUP_DB}"
        
        # 데이터베이스 존재 확인
        DB_EXISTS=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SHOW DATABASES LIKE '${TARGET_DB}';" -s 2>/dev/null)
        if [ -z "$DB_EXISTS" ]; then
            echo -e "${YELLOW}데이터베이스 '${TARGET_DB}'가 존재하지 않습니다.${NC}"
            read -p "생성하시겠습니까? (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "CREATE DATABASE IF NOT EXISTS \`${TARGET_DB}\` DEFAULT CHARACTER SET ${CHARSET} COLLATE ${COLLATION};"
                echo -e "${GREEN}✓ 데이터베이스가 생성되었습니다.${NC}"
            else
                echo "복원이 취소되었습니다."
                exit 0
            fi
        else
            echo -e "${YELLOW}경고: 기존 데이터베이스 '${TARGET_DB}'의 데이터가 덮어씌워집니다!${NC}"
            read -p "계속하시겠습니까? (y/N): " -n 1 -r
            echo
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                echo "복원이 취소되었습니다."
                exit 0
            fi
        fi
    fi
    
    # 백업 파일 크기 확인
    FILE_SIZE=$(stat -c%s "${BACKUP_PATH}/backup.sql.gz" 2>/dev/null || stat -f%z "${BACKUP_PATH}/backup.sql.gz" 2>/dev/null)
    FILE_SIZE_MB=$((FILE_SIZE / 1024 / 1024))
    
    echo ""
    echo -e "${YELLOW}복원 시작...${NC}"
    echo "백업 파일 크기: ${FILE_SIZE_MB}MB (압축)"
    echo ""
    
    # 복원 실행
    if [ "$BACKUP_TYPE" = "all" ]; then
        # 모든 데이터베이스 복원
        docker exec ${CONTAINER_NAME} bash -c "
            cd /dump/${BACKUP_NAME}
            pv -s ${FILE_SIZE} backup.sql.gz | zcat | sed 's/DEFINER=[^*]*\*/\*/g' | mariadb -uroot -p'${ROOT_PASSWORD}'
        "
    else
        # 특정 데이터베이스 복원
        docker exec ${CONTAINER_NAME} bash -c "
            cd /dump/${BACKUP_NAME}
            pv -s ${FILE_SIZE} backup.sql.gz | zcat | sed 's/DEFINER=[^*]*\*/\*/g' | mariadb -uroot -p'${ROOT_PASSWORD}' ${TARGET_DB}
        "
    fi
    
    if [ $? -eq 0 ]; then
        echo ""
        echo -e "${GREEN}✓ 복원이 완료되었습니다!${NC}"
        
        # 복원 후 테이블 수 확인
        if [ -n "$TARGET_DB" ]; then
            TABLE_COUNT=$(docker exec ${CONTAINER_NAME} mariadb -uroot -p"${ROOT_PASSWORD}" -e "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='${TARGET_DB}';" -s 2>/dev/null)
            echo "복원된 테이블 수: $TABLE_COUNT"
        fi
    else
        echo ""
        echo -e "${RED}✗ 복원 중 오류가 발생했습니다.${NC}"
        exit 1
    fi
}

# 메인 처리
# help 옵션 처리
if [ "$1" = "help" ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
    show_usage
    exit 0
fi

if [ $# -eq 0 ]; then
    # 인자가 없으면 대화형 모드
    if ! show_backups; then
        exit 1
    fi
    
    echo ""
    read -p "복원할 백업 번호를 선택하세요 (0: 취소): " BACKUP_NUM
    
    if [ "$BACKUP_NUM" = "0" ] || [ -z "$BACKUP_NUM" ]; then
        echo "복원이 취소되었습니다."
        exit 0
    fi
    
    if [ "$BACKUP_NUM" -lt 1 ] || [ "$BACKUP_NUM" -gt ${#BACKUP_LIST[@]} ]; then
        echo -e "${RED}잘못된 선택입니다.${NC}"
        exit 1
    fi
    
    SELECTED_BACKUP="${BACKUP_LIST[$((BACKUP_NUM-1))]}"
    restore_backup "$SELECTED_BACKUP"
    
elif [ -f "$1" ]; then
    # 파일이 지정된 경우 - 외부 파일 복원
    restore_external_file "$1" "$2"
    
else
    # 백업 디렉토리명이 지정된 경우
    restore_backup "$1"
fi