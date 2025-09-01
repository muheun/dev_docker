#!/bin/bash

# Qdrant 서비스 시작 스크립트
# 현재 스크립트의 디렉토리 기준으로 경로 설정
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$SERVICE_DIR")"

# common.sh 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Qdrant 서비스 시작" "$SERVICE_DIR"

# .env 파일 로드
load_env "$SERVICE_DIR"

# 디렉토리 생성
print_info "필요한 디렉토리 생성 중..."
cd "$SERVICE_DIR"
mkdir -p data/storage snapshots init config

# 네트워크 생성 (없으면)
print_info "Docker 네트워크 확인 중..."
NETWORK=${NETWORK_NAME:-dev-network}
if ! docker network ls --format "{{.Name}}" | grep -q "^${NETWORK}$"; then
    print_info "${NETWORK} 생성 중..."
    docker network create ${NETWORK} 2>/dev/null || true
else
    print_success "${NETWORK} 이미 존재"
fi

# Docker Compose 실행
print_info "Qdrant 서비스 시작 중..."
cd "$SERVICE_DIR"
docker-compose up -d

# 서비스 시작 확인
sleep 3
if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    print_success "Qdrant 서비스가 성공적으로 시작되었습니다!"
    echo ""
    print_section "접속 정보"
    echo "웹 UI: http://localhost:${REST_PORT:-16333}"
    echo "REST API: http://localhost:${REST_PORT:-16333}"
    echo "gRPC API: localhost:${GRPC_PORT:-16334}"
    echo ""
    print_info "웹 UI에서 컬렉션 관리, 벡터 검색, 모니터링이 가능합니다."
    
    if [ -n "$API_KEY" ]; then
        print_warning "API 키가 설정되어 있습니다. 모든 요청에 API 키가 필요합니다."
        echo "헤더: api-key: $API_KEY"
    else
        print_info "API 키가 설정되지 않았습니다. (개발 환경)"
    fi
else
    print_error "Qdrant 서비스 시작에 실패했습니다."
    echo "로그 확인: docker logs ${CONTAINER_NAME}"
    exit 1
fi

echo ""
print_info "상태 확인: docker-compose ps"
print_info "로그 확인: docker logs -f ${CONTAINER_NAME}"
print_info "CLI 도구: ./scripts/cli.sh help"