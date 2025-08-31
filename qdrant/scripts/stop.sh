#!/bin/bash

# Qdrant 서비스 정지 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$SERVICE_DIR")"

# common.sh 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Qdrant 서비스 정지" "$SERVICE_DIR"

# 정지 옵션 처리
REMOVE_CONTAINER=false
if [ "$1" = "--down" ] || [ "$1" = "-d" ]; then
    REMOVE_CONTAINER=true
fi

cd "$SERVICE_DIR"

if [ "$REMOVE_CONTAINER" = true ]; then
    print_info "Qdrant 컨테이너를 정지하고 제거합니다..."
    docker-compose down
    print_success "Qdrant 컨테이너가 제거되었습니다."
else
    print_info "Qdrant 서비스를 정지합니다..."
    docker-compose stop
    print_success "Qdrant 서비스가 정지되었습니다."
    print_info "컨테이너를 제거하려면: $0 --down"
fi

echo ""
print_info "서비스를 다시 시작하려면: ./scripts/start.sh"