#!/bin/bash
# Tibero 백업 스크립트 - 스키마 백업 및 관리

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
fi

# 기본값 설정
CONTAINER_NAME="${CONTAINER_NAME:-dev-tibero1}"
BACKUP_DIR="${BACKUP_DIR:-$SERVICE_DIR/dump}"

# 컨테이너 실행 확인
check_container() {
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${RED}오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!${NC}"
        echo "컨테이너를 먼저 시작하세요:"
        echo "  ./scripts/start.sh"
        exit 1
    fi
}

# 사용법 표시
show_usage() {
    echo -e "${GREEN}Tibero 백업 도구${NC}"
    echo ""
    echo "사용법: $0 [옵션] [사용자명]"
    echo ""
    echo "옵션:"
    echo "  list        백업 목록 보기"
    echo "  [사용자명]   특정 사용자 백업 (기본: ${USER})"
    echo ""
    echo "예제:"
    echo "  $0              # 기본 사용자 백업"
    echo "  $0 list         # 백업 목록 보기"
    echo "  $0 myuser       # myuser 스키마 백업"
}

# 백업 목록 표시
list_backups() {
    echo -e "${GREEN}백업 목록:${NC}"
    echo ""
    if [ -d "${BACKUP_DIR}" ]; then
        for dir in ${BACKUP_DIR}/*/; do
            if [ -d "$dir" ]; then
                dirname=$(basename "$dir")
                # 백업 정보 파일이 있으면 읽기
                if [ -f "${dir}backup_info.json" ]; then
                    # 실제 백업 파일 크기 확인
                    if [ -f "${dir}backup.dat" ]; then
                        ACTUAL_SIZE=$(du -h "${dir}backup.dat" | cut -f1)
                        DIR_SIZE=$(du -sh "$dir" | cut -f1)
                        
                        # JSON에서 정보 읽기
                        USERNAME=$(grep '"username"' "${dir}backup_info.json" | cut -d'"' -f4)
                        DATE=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1)
                        CHARSET=$(grep '"character_set"' "${dir}backup_info.json" | cut -d'"' -f4)
                        
                        echo "  $dirname"
                        echo "    사용자: $USERNAME"
                        echo "    날짜: $DATE"
                        echo "    캐릭터셋: ${CHARSET:-N/A}"
                        echo "    백업 파일: $ACTUAL_SIZE (디렉토리 전체: $DIR_SIZE)"
                        echo ""
                    else
                        echo "  $dirname - ${RED}백업 파일 없음!${NC}"
                        echo ""
                    fi
                else
                    # 폴더만 있는 경우
                    echo "  $dirname"
                fi
            fi
        done 2>/dev/null || echo "백업이 없습니다."
    else
        echo "백업 디렉토리가 없습니다."
    fi
}

# 메인 처리
case "$1" in
    list)
        list_backups
        exit 0
        ;;
    --help|-h)
        show_usage
        exit 0
        ;;
esac

# 컨테이너 확인
check_container

# 사용자명 확인 (기본값: .env의 USER)
USERNAME="${1:-$USER}"

# 패스워드 설정
if [ "$USERNAME" = "$USER" ]; then
    # .env의 사용자인 경우 .env의 패스워드 사용
    USER_PASSWORD="$PASSWORD"
else
    # 다른 사용자인 경우 패스워드 입력
    echo -e "${YELLOW}사용자 $USERNAME의 패스워드를 입력하세요:${NC}"
    read -s USER_PASSWORD
    echo ""
fi

# 백업 폴더 생성
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_SUBDIR="${BACKUP_DIR}/${TIMESTAMP}_${USERNAME}"
mkdir -p "${BACKUP_SUBDIR}"

echo -e "${BLUE}백업 시작: ${USERNAME}${NC}"
echo "백업 위치: ${BACKUP_SUBDIR}"
echo ""

# 1. 바이너리 백업 (dat 파일)
echo -e "${YELLOW}1. 바이너리 백업 중...${NC}"

# 백업 폴더명에서 타임스탬프 추출
BACKUP_TIMESTAMP=$(basename "${BACKUP_SUBDIR}")

# tbexport 실행 (고유한 파일명 사용)
docker exec -u root ${CONTAINER_NAME} su - tibero -c "
    tbexport username=${USERNAME} password=${USER_PASSWORD} sid=${SID} \
    file=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.dat \
    log=/opt/tibero/dump/backup_${BACKUP_TIMESTAMP}.log \
    USER=${USERNAME}
"

if [ $? -eq 0 ]; then
    # 백업 파일을 올바른 위치로 이동
    mv "${SERVICE_DIR}/dump/backup_${BACKUP_TIMESTAMP}.dat" "${BACKUP_SUBDIR}/backup.dat"
    mv "${SERVICE_DIR}/dump/backup_${BACKUP_TIMESTAMP}.log" "${BACKUP_SUBDIR}/backup.log"
    
    echo -e "${GREEN}✓ 바이너리 백업 완료${NC}"
else
    echo -e "${RED}✗ 바이너리 백업 실패${NC}"
    # 로그 내용 표시
    cat "${SERVICE_DIR}/dump/backup_${BACKUP_TIMESTAMP}.log" 2>/dev/null | tail -20
    exit 1
fi

# 2. 백업 정보 파일 생성
echo ""
echo -e "${YELLOW}2. 백업 정보 생성 중...${NC}"

# 백업 파일 크기 확인
BACKUP_SIZE=$(du -h "${BACKUP_SUBDIR}/backup.dat" 2>/dev/null | cut -f1 || echo "N/A")

# 현재 데이터베이스 캐릭터셋 확인
DB_CHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')
DB_NCHARSET=$(docker exec -u root ${CONTAINER_NAME} su - tibero -c "echo 'SELECT VALUE FROM V\$NLS_PARAMETERS WHERE PARAMETER = '\''NLS_NCHAR_CHARACTERSET'\'';' | tbsql -s sys/tibero" 2>/dev/null | grep -A2 "VALUE" | grep -v "^VALUE" | grep -v "^-" | tr -d '[:space:]')

# backup.log에서 export 캐릭터셋 확인
EXPORT_CHARSET=$(grep "Export character set:" "${BACKUP_SUBDIR}/backup.log" 2>/dev/null | cut -d: -f2 | tr -d ' ' | tr -d '-' || echo "$DB_CHARSET")
EXPORT_NCHARSET=$(grep "Export national character set:" "${BACKUP_SUBDIR}/backup.log" 2>/dev/null | cut -d: -f2 | tr -d ' ' | tr -d '-' || echo "$DB_NCHARSET")

cat > "${BACKUP_SUBDIR}/backup_info.json" << EOF
{
  "backup_date": "$(date -Iseconds)",
  "username": "${USERNAME}",
  "backup_type": "full_user",
  "tibero_version": "7.2.3",
  "backup_dir": "${BACKUP_SUBDIR}",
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

echo ""
echo -e "${GREEN}✓ 백업이 완료되었습니다!${NC}"
echo "백업 위치: ${BACKUP_SUBDIR}"
echo ""
echo "백업 내용:"
ls -la "${BACKUP_SUBDIR}/"