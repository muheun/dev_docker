#!/bin/bash

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 스크립트 디렉토리 확인
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo -e "${RED}오류: .env 파일을 찾을 수 없습니다.${NC}"
    exit 1
fi

# 기본값 설정
TIBERO_SID=${SID:-devdb}
TIBERO_CONTAINER=${CONTAINER_NAME:-dev-tibero1}
TIBERO_DATA_DIR="$SERVICE_DIR/data"

echo -e "${BLUE}=================================================="
echo " Tibero 데이터베이스 초기화"
echo "=================================================="
echo -e "${NC}"

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${TIBERO_CONTAINER}$"; then
    echo -e "${RED}오류: ${TIBERO_CONTAINER} 컨테이너가 실행 중이지 않습니다!${NC}"
    echo "먼저 컨테이너를 시작하세요:"
    echo "  ./scripts/start.sh"
    exit 1
fi

echo "Tibero 데이터베이스를 초기화합니다..."
echo "  SID: ${TIBERO_SID}"
echo ""

# 캐릭터셋 선택
echo "데이터베이스 캐릭터셋을 선택하세요:"
echo "1) UTF8 (권장) - 유니코드, 모든 언어 지원"
echo "2) MSWIN949 - Windows 한글 환경 호환"
read -p "선택 [1-2] (기본값: 1): " charset_choice
charset_choice=${charset_choice:-1}

case $charset_choice in
    1)
        CHARSET="UTF8"
        ;;
    2)
        CHARSET="MSWIN949"
        ;;
    *)
        echo -e "${YELLOW}잘못된 선택입니다. UTF8을 사용합니다.${NC}"
        CHARSET="UTF8"
        ;;
esac

echo -e "${GREEN}선택된 캐릭터셋: $CHARSET${NC}"
echo ""

# 초기화 명령 실행
echo -e "${YELLOW}데이터베이스 초기화 중... (약 30초 소요)${NC}"

docker exec -i ${TIBERO_CONTAINER} bash << EOF
set -e

# 환경 변수 설정
source /etc/profile.d/tibero.sh

# gen_tip.sh 실행 
cd \$TB_HOME/config
./gen_tip.sh

# 데이터베이스 생성
cd \$TB_HOME/bin
./tbcreate -c $CHARSET

# Tibero 시작
tbboot

# 초기화 완료 대기
sleep 10

echo "초기화가 완료되었습니다!"
EOF

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ Tibero 초기화가 성공적으로 완료되었습니다!${NC}"
    echo ""
    echo "다음 단계:"
    echo "1. 사용자 생성: ./scripts/2.create-user.sh"
    echo "2. SQL 접속: ./scripts/cli.sh sql"
else
    echo -e "${RED}✗ Tibero 초기화 중 오류가 발생했습니다.${NC}"
    echo "로그 확인: docker logs ${TIBERO_CONTAINER}"
    exit 1
fi