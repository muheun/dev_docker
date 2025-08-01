#!/bin/bash

# Oracle 서비스 중지 스크립트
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

# --down 옵션 확인
DOWN_OPTION=false
if [ "$1" = "--down" ]; then
    DOWN_OPTION=true
fi

# 컨테이너 실행 상태 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    if docker ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${YELLOW}${CONTAINER_NAME}는 이미 중지되어 있습니다.${NC}"
        if [ "$DOWN_OPTION" = true ]; then
            echo -e "${BLUE}컨테이너를 제거합니다...${NC}"
            cd "$SERVICE_DIR"
            docker-compose down
        fi
    else
        echo -e "${YELLOW}${CONTAINER_NAME} 컨테이너가 존재하지 않습니다.${NC}"
    fi
    exit 0
fi

if [ "$DOWN_OPTION" = true ]; then
    # 컨테이너 중지 및 제거
    echo -e "${BLUE}Oracle 서비스를 중지하고 컨테이너를 제거합니다...${NC}"
    cd "$SERVICE_DIR"
    docker-compose down
    
    echo ""
    echo -e "${GREEN}✓ Oracle 서비스가 중지되고 컨테이너가 제거되었습니다.${NC}"
    echo -e "${YELLOW}주의: 데이터는 ./data 디렉토리에 보존됩니다.${NC}"
else
    # 컨테이너만 중지
    echo -e "${BLUE}Oracle 서비스를 중지합니다...${NC}"
    docker stop ${CONTAINER_NAME}
    
    # 중지 확인
    echo ""
    echo -e "${BLUE}중지 상태 확인 중...${NC}"
    sleep 2
    
    if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
        echo -e "${GREEN}✓ ${CONTAINER_NAME}가 성공적으로 중지되었습니다!${NC}"
        echo ""
        echo -e "${BLUE}중지된 컨테이너:${NC}"
        docker ps -a --filter "name=${CONTAINER_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
        echo ""
        echo -e "${YELLOW}팁: 컨테이너를 완전히 제거하려면 다음 명령을 사용하세요:${NC}"
        echo "  $0 --down"
    else
        echo -e "${RED}✗ 컨테이너 중지 실패${NC}"
        exit 1
    fi
fi