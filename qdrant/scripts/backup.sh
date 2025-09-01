#!/bin/bash

# Qdrant 전체 백업 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$SERVICE_DIR")"

# common.sh 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Qdrant 전체 백업" "$SERVICE_DIR"

# .env 파일 로드
load_env "$SERVICE_DIR"

# 컨테이너 실행 상태 확인
check_container "$CONTAINER_NAME"

# API 설정
API_URL="http://localhost:${REST_PORT:-16333}"

# API 키 헤더 설정
if [ -n "$API_KEY" ]; then
    API_HEADER="-H \"api-key: $API_KEY\""
else
    API_HEADER=""
fi

print_header "Qdrant 컬렉션별 백업"

# 타임스탬프 생성
timestamp=$(generate_timestamp)
backup_dir="${SERVICE_DIR}/dump/${timestamp}"
mkdir -p "$backup_dir"

# 컬렉션 목록 가져오기
print_info "컬렉션 목록 조회 중..."
collections=$(eval "curl -s $API_HEADER \"$API_URL/collections\"" | jq -r '.result.collections[].name' 2>/dev/null)

if [ -z "$collections" ]; then
    print_warning "백업할 컬렉션이 없습니다."
    exit 0
fi

# 백업 정보 초기화
collections_array=()
total_size=0
success_count=0
fail_count=0

# 각 컬렉션별로 스냅샷 생성 및 다운로드
for collection in $collections; do
    print_info "컬렉션 백업: $collection"
    
    # 스냅샷 생성
    snapshot_result=$(eval "curl -s -X POST $API_HEADER \"$API_URL/collections/$collection/snapshots\"")
    
    if echo "$snapshot_result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        snapshot_name=$(echo "$snapshot_result" | jq -r '.result.name')
        
        # 스냅샷 다운로드
        eval "curl -s $API_HEADER \"$API_URL/collections/$collection/snapshots/$snapshot_name\" \
             -o \"$backup_dir/${collection}.snapshot\" \
             --progress-bar"
        
        if [ -f "$backup_dir/${collection}.snapshot" ]; then
            file_size=$(du -sh "$backup_dir/${collection}.snapshot" | cut -f1)
            collections_array+=("{\"name\": \"$collection\", \"size\": \"$file_size\"}")
            success_count=$((success_count + 1))
            print_success "✓ $collection 백업 완료 ($file_size)"
        else
            fail_count=$((fail_count + 1))
            print_warning "⚠ $collection 백업 실패"
        fi
    else
        fail_count=$((fail_count + 1))
        print_warning "⚠ $collection 스냅샷 생성 실패"
        echo "에러 응답: $snapshot_result"
    fi
done

# 백업 정보 저장
collections_json=$(printf "%s," "${collections_array[@]}" | sed 's/,$//')
cat > "$backup_dir/backup_info.json" <<EOF
{
    "backup_date": "$(date -Iseconds)",
    "backup_type": "collections",
    "collections": [$collections_json],
    "success_count": $success_count,
    "fail_count": $fail_count
}
EOF

# 백업 결과
echo ""
print_section "백업 결과"
if [ $success_count -gt 0 ]; then
    print_success "성공: $success_count개 컬렉션"
fi
if [ $fail_count -gt 0 ]; then
    print_warning "실패: $fail_count개 컬렉션"
fi

# 전체 백업 크기
total_size=$(du -sh "$backup_dir" | cut -f1)
echo "전체 크기: $total_size"
echo "백업 위치: $backup_dir"
echo ""
print_info "복원 명령: ./scripts/restore.sh $timestamp"

# 오래된 백업 정리 제안
backup_count=$(ls -1d "${SERVICE_DIR}/dump"/*/ 2>/dev/null | wc -l)
if [ $backup_count -gt 5 ]; then
    print_warning "백업이 ${backup_count}개 있습니다. 오래된 백업 정리를 고려하세요."
fi