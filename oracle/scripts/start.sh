#!/bin/bash

# Oracle 서비스 시작 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
if [ -f "$PROJECT_ROOT/scripts/common.sh" ]; then
    source "$PROJECT_ROOT/scripts/common.sh"
else
    # 색상 정의 (fallback)
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    NC='\033[0m' # No Color
fi

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo -e "${RED}오류: .env 파일을 찾을 수 없습니다.${NC}"
    exit 1
fi

echo -e "${GREEN}Oracle 서비스를 시작합니다...${NC}"

# 네트워크 존재 확인 및 생성
if ! docker network ls | grep -q "${NETWORK_NAME}"; then
    echo -e "${YELLOW}네트워크 ${NETWORK_NAME}을 생성합니다...${NC}"
    docker network create ${NETWORK_NAME}
fi

# 이미지 존재 확인
if ! docker images --format '{{.Repository}}:{{.Tag}}' | grep -q "dev-oracle1-custom:latest"; then
    echo -e "${YELLOW}dev-oracle1-custom 이미지를 찾을 수 없습니다. 이미지를 빌드합니다...${NC}"
    echo -e "${BLUE}이미지 빌드는 5-10분 정도 소요됩니다...${NC}"
    cd "$SERVICE_DIR"
    if ! docker build -t dev-oracle1-custom .; then
        echo -e "${RED}✗ 이미지 빌드 실패${NC}"
        exit 1
    fi
    echo -e "${GREEN}✓ 이미지 빌드 완료${NC}"
fi

# 컨테이너가 이미 실행 중인지 확인
if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${YELLOW}${CONTAINER_NAME}가 이미 실행 중입니다.${NC}"
    exit 0
fi

# 컨테이너가 중지되어 있는지 확인
if docker ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${BLUE}중지된 ${CONTAINER_NAME}를 시작합니다...${NC}"
    docker start ${CONTAINER_NAME}
else
    # 새로운 컨테이너 시작
    echo -e "${BLUE}새로운 Oracle 컨테이너를 생성합니다...${NC}"
    
    # Named Volume 확인 및 삭제 옵션
    if docker volume ls --format '{{.Name}}' | grep -q "^oracle_data$"; then
        echo ""
        echo -e "${YELLOW}⚠️  기존 Oracle 데이터 볼륨이 존재합니다.${NC}"
        echo -e "${YELLOW}이 볼륨을 삭제하고 새로 시작하시겠습니까?${NC}"
        echo -e "${RED}경고: 볼륨을 삭제하면 모든 기존 데이터가 영구적으로 삭제됩니다!${NC}"
        echo ""
        
        if command -v confirm >/dev/null 2>&1; then
            # 공통 함수 사용
            if confirm "Oracle 데이터 볼륨을 삭제하시겠습니까?" "N"; then
                echo -e "${RED}Oracle 데이터 볼륨을 삭제합니다...${NC}"
                if docker volume rm oracle_data 2>/dev/null; then
                    echo -e "${GREEN}✓ 볼륨이 삭제되었습니다. 새로 설치합니다.${NC}"
                else
                    echo -e "${RED}✗ 볼륨 삭제 실패${NC}"
                    exit 1
                fi
            else
                echo -e "${BLUE}기존 볼륨을 유지합니다.${NC}"
            fi
        else
            # Fallback: 직접 구현
            read -p "볼륨 삭제 (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                echo -e "${RED}Oracle 데이터 볼륨을 삭제합니다...${NC}"
                if docker volume rm oracle_data 2>/dev/null; then
                    echo -e "${GREEN}✓ 볼륨이 삭제되었습니다. 새로 설치합니다.${NC}"
                else
                    echo -e "${RED}✗ 볼륨 삭제 실패${NC}"
                    exit 1
                fi
            else
                echo -e "${BLUE}기존 볼륨을 유지합니다.${NC}"
            fi
        fi
        echo ""
    fi
    
    echo -e "${YELLOW}주의: Oracle Database 초기 설정에 10-15분 정도 소요됩니다.${NC}"
    cd "$SERVICE_DIR"
    docker-compose up -d
fi

# 시작 확인
echo ""
echo -e "${BLUE}컨테이너 상태 확인 중...${NC}"
sleep 3

if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${GREEN}✓ ${CONTAINER_NAME}가 성공적으로 시작되었습니다!${NC}"
    echo ""
    echo -e "${BLUE}컨테이너 정보:${NC}"
    docker ps --filter "name=${CONTAINER_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
    echo ""
    echo -e "${YELLOW}데이터베이스가 준비될 때까지 기다려주세요...${NC}"
    echo -e "${YELLOW}진행 상태는 다음 명령어로 확인할 수 있습니다:${NC}"
    echo "  docker logs -f ${CONTAINER_NAME}"
    echo ""
    echo -e "${GREEN}Oracle Database 접속 정보:${NC}"
    echo "  호스트: localhost"
    echo "  포트: ${PORT}"
    echo "  SID: XE"
    echo "  SYS 비밀번호: ${SYS_PASSWORD}"
    echo "  SYSTEM 비밀번호: ${SYSTEM_PASSWORD}"
else
    echo -e "${RED}✗ 컨테이너 시작 실패${NC}"
    echo "로그 확인: docker logs ${CONTAINER_NAME}"
    exit 1
fi