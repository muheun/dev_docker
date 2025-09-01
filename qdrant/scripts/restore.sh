#!/bin/bash

# Qdrant 전체 복원 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$SERVICE_DIR")"

# common.sh 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Qdrant 전체 복원" "$SERVICE_DIR"

# .env 파일 로드
load_env "$SERVICE_DIR"

# 컨테이너 실행 상태 확인
check_container "$CONTAINER_NAME"

# API 설정
API_URL="http://localhost:${REST_PORT:-16333}"
backup_base_dir="${SERVICE_DIR}/dump"

# API 키 헤더 설정
if [ -n "$API_KEY" ]; then
    API_HEADER="-H \"api-key: $API_KEY\""
    DOCKER_API_HEADER="-H 'api-key: $API_KEY'"
else
    API_HEADER=""
    DOCKER_API_HEADER=""
fi

# 메인 실행
if [ -n "$1" ]; then
    # 명령줄 인자로 타임스탬프가 제공된 경우 (역호환성)
    backup_timestamp="$1"
else
    # 대화형 모드 - 백업 목록 수집 및 선택
    backups=()
    backup_info=()
    
    # 백업 목록 수집
    for dir in "$backup_base_dir"/*/; do
        if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ]; then
            dirname=$(basename "$dir")
            backup_date=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1 2>/dev/null)
            backup_size=$(du -sh "$dir" | cut -f1)
            collection_count=$(jq '.success_count' "${dir}backup_info.json" 2>/dev/null || echo "0")
            
            backups+=("$dirname")
            backup_info+=("$backup_date - $collection_count개 컬렉션 ($backup_size)")
        fi
    done
    
    if [ ${#backups[@]} -eq 0 ]; then
        print_error "복원 가능한 백업이 없습니다."
        exit 1
    fi
    
    # 메뉴 표시 및 선택
    select_menu_with_cancel "복원할 백업 선택" "${backup_info[@]}"
    result=$?
    
    if [ $result -eq 255 ]; then
        echo "복원이 취소되었습니다."
        exit 0
    fi
    
    # SELECTED_MENU_INDEX는 common.sh에서 설정됨
    backup_timestamp="${backups[$SELECTED_MENU_INDEX]}"
fi

if [ -z "$backup_timestamp" ]; then
    print_error "백업이 선택되지 않았습니다."
    exit 1
fi

backup_dir="$backup_base_dir/$backup_timestamp"

if [ ! -d "$backup_dir" ]; then
    print_error "백업을 찾을 수 없습니다: $backup_dir"
    exit 1
fi

print_header "Qdrant 컬렉션별 복원"

# 백업 정보 표시
if [ -f "$backup_dir/backup_info.json" ]; then
    print_section "백업 정보"
    echo "백업 날짜: $(jq -r '.backup_date' "$backup_dir/backup_info.json")"
    echo "백업 타입: $(jq -r '.backup_type' "$backup_dir/backup_info.json")"
    echo "컬렉션 수: $(jq -r '.success_count' "$backup_dir/backup_info.json")"
    echo ""
fi

print_warning "복원하려는 컬렉션이 이미 존재하면 덮어씁니다!"
if ! confirm "계속하시겠습니까?" "N"; then
    echo "복원이 취소되었습니다."
    exit 0
fi

# 복원 카운터
success_count=0
fail_count=0

# 각 스냅샷 파일 복원
for snapshot_file in "$backup_dir"/*.snapshot; do
    if [ -f "$snapshot_file" ]; then
        # 파일명에서 컬렉션 이름 추출
        collection_name=$(basename "$snapshot_file" .snapshot)
        
        print_info "컬렉션 복원: $collection_name"
        
        # 기존 컬렉션 확인 및 삭제
        existing=$(eval "curl -s $API_HEADER \"$API_URL/collections/$collection_name\"" 2>/dev/null)
        if echo "$existing" | jq -e '.status == "ok"' > /dev/null 2>&1; then
            print_info "기존 컬렉션 삭제 중..."
            eval "curl -s -X DELETE $API_HEADER \"$API_URL/collections/$collection_name\"" > /dev/null 2>&1
            sleep 1
        fi
        
        # 파일 크기 확인
        file_size=$(stat -f%z "$snapshot_file" 2>/dev/null || stat -c%s "$snapshot_file" 2>/dev/null)
        file_size_mb=$((file_size / 1024 / 1024))
        
        if [ "$file_size_mb" -lt 30 ]; then
            # 작은 파일은 직접 업로드
            print_info "스냅샷 업로드 중... (${file_size_mb}MB)"
            
            # 스냅샷 업로드 (컬렉션이 없으면 자동 생성됨)
            result=$(eval "curl -s -X POST $API_HEADER \
                -F \"snapshot=@$snapshot_file\" \
                \"$API_URL/collections/$collection_name/snapshots/upload?priority=snapshot\"")
        else
            # 큰 파일은 컨테이너 내부에서 처리
            print_info "스냅샷 파일을 컨테이너로 복사 중... (${file_size_mb}MB)"
            docker cp "$snapshot_file" "$CONTAINER_NAME:/tmp/${collection_name}.snapshot"
            
            # 컨테이너 내부에서 복원 실행 (컬렉션이 없으면 자동 생성됨)
            result=$(docker exec "$CONTAINER_NAME" sh -c "curl -s -X POST $DOCKER_API_HEADER \
                -F 'snapshot=@/tmp/${collection_name}.snapshot' \
                'http://localhost:6333/collections/$collection_name/snapshots/upload?priority=snapshot'")
            
            # 임시 파일 정리
            docker exec "$CONTAINER_NAME" rm -f "/tmp/${collection_name}.snapshot"
        fi
        
        if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
            print_success "✓ $collection_name 복원 완료"
            success_count=$((success_count + 1))
        else
            print_warning "⚠ $collection_name 복원 실패"
            echo "오류: $result"
            fail_count=$((fail_count + 1))
        fi
    fi
done

# 복원 결과 요약
echo ""
print_section "복원 결과"
if [ "$success_count" -gt 0 ]; then
    print_success "성공: ${success_count}개 컬렉션"
fi
if [ "$fail_count" -gt 0 ]; then
    print_warning "실패: ${fail_count}개 컬렉션"
fi
if [ "$success_count" -eq 0 ] && [ "$fail_count" -eq 0 ]; then
    print_warning "복원할 스냅샷 파일이 없습니다"
fi

# 복원 후 상태 확인
if [ "$success_count" -gt 0 ]; then
    echo ""
    print_section "복원 후 상태"
    collections=$(eval "curl -s $API_HEADER \"$API_URL/collections\"" | jq -r '.result.collections[].name' 2>/dev/null)
    if [ -n "$collections" ]; then
        echo "활성 컬렉션:"
        echo "$collections" | while read -r col; do
            if [ -n "$col" ]; then
                info=$(eval "curl -s $API_HEADER \"$API_URL/collections/$col\"" | jq '.result' 2>/dev/null)
                points_count=$(echo "$info" | jq '.points_count' 2>/dev/null)
                echo "  - $col (포인트: ${points_count:-0}개)"
            fi
        done
    fi
    print_success "복원 완료!"
else
    print_error "복원 실패"
fi