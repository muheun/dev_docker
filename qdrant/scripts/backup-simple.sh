#!/bin/bash

# Qdrant 간단 백업 스크립트 (테스트용)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$SERVICE_DIR")"

# common.sh 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Qdrant 백업 (간단)" "$SERVICE_DIR"

# 컨테이너 실행 상태 확인
check_container "$CONTAINER_NAME"

# API 설정
API_URL="http://localhost:${REST_PORT:-16333}"

# 컬렉션 목록 가져오기
print_info "컬렉션 목록 조회 중..."
collections=$(curl -s "$API_URL/collections" | jq -r '.result.collections[]?.name' 2>/dev/null)

if [ -z "$collections" ]; then
    print_error "백업할 컬렉션이 없습니다."
    exit 1
fi

# 컬렉션 표시
echo "백업 가능한 컬렉션:"
echo "$collections"
echo ""

# 컬렉션 선택
read -p "백업할 컬렉션 이름 입력 (또는 'ALL' 입력): " collection_name

if [ -z "$collection_name" ]; then
    print_error "컬렉션 이름을 입력해주세요."
    exit 1
fi

# 타임스탬프 생성
timestamp=$(date +%Y%m%d_%H%M%S)
snapshot_dir="${SERVICE_DIR}/snapshots/${timestamp}"
mkdir -p "$snapshot_dir"

if [ "$collection_name" = "ALL" ] || [ "$collection_name" = "all" ]; then
    # 전체 백업
    print_header "전체 컬렉션 백업"
    
    print_info "전체 스냅샷 생성 중..."
    result=$(curl -s -X POST "$API_URL/snapshots")
    
    if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        snapshot_name=$(echo "$result" | jq -r '.result.name')
        print_success "스냅샷 생성 완료: $snapshot_name"
        
        # 다운로드
        print_info "스냅샷 다운로드 중..."
        curl -s "$API_URL/snapshots/$snapshot_name" \
             -o "$snapshot_dir/full_snapshot.tar" \
             --progress-bar
        
        # 메타데이터 저장
        cat > "$snapshot_dir/backup_info.json" <<EOF
{
    "backup_date": "$(date -Iseconds)",
    "backup_type": "full",
    "snapshot_name": "$snapshot_name",
    "collections": "all"
}
EOF
        
        print_success "백업 완료: $snapshot_dir/full_snapshot.tar"
    else
        print_error "스냅샷 생성 실패"
        echo "$result" | jq '.'
        rm -rf "$snapshot_dir"
        exit 1
    fi
else
    # 개별 컬렉션 백업
    print_header "컬렉션 백업: $collection_name"
    
    print_info "컬렉션 스냅샷 생성 중..."
    result=$(curl -s -X POST "$API_URL/collections/$collection_name/snapshots")
    
    if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        snapshot_name=$(echo "$result" | jq -r '.result.name')
        print_success "스냅샷 생성 완료: $snapshot_name"
        
        # 다운로드
        print_info "스냅샷 다운로드 중..."
        curl -s "$API_URL/collections/$collection_name/snapshots/$snapshot_name" \
             -o "$snapshot_dir/${collection_name}_snapshot.tar" \
             --progress-bar
        
        # 컬렉션 정보 저장
        collection_info=$(curl -s "$API_URL/collections/$collection_name")
        
        # 메타데이터 저장
        cat > "$snapshot_dir/backup_info.json" <<EOF
{
    "backup_date": "$(date -Iseconds)",
    "backup_type": "collection",
    "collection_name": "$collection_name",
    "snapshot_name": "$snapshot_name",
    "collection_config": $(echo "$collection_info" | jq '.result.config' 2>/dev/null || echo "{}")
}
EOF
        
        print_success "백업 완료: $snapshot_dir/${collection_name}_snapshot.tar"
    else
        print_error "스냅샷 생성 실패"
        echo "$result" | jq '.'
        rm -rf "$snapshot_dir"
        exit 1
    fi
fi

# 백업 정보 표시
echo ""
print_section "백업 정보"
echo "위치: $snapshot_dir"
echo "크기: $(du -sh "$snapshot_dir" | cut -f1)"
echo "타임스탬프: $timestamp"