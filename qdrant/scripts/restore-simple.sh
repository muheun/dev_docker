#!/bin/bash

# Qdrant 간단 복원 스크립트 (테스트용)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$SERVICE_DIR")"

# common.sh 로드
source "$PROJECT_ROOT/_lib/common.sh"

# 스크립트 초기화
init_script "Qdrant 복원 (간단)" "$SERVICE_DIR"

# 컨테이너 실행 상태 확인
check_container "$CONTAINER_NAME"

# API 설정
API_URL="http://localhost:${REST_PORT:-16333}"

# 백업 디렉토리 확인
backup_dir="${SERVICE_DIR}/snapshots"

if [ ! -d "$backup_dir" ]; then
    print_error "백업 디렉토리가 존재하지 않습니다: $backup_dir"
    exit 1
fi

# 백업 목록 표시
print_section "사용 가능한 백업"
for dir in "$backup_dir"/*/; do
    if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ]; then
        dirname=$(basename "$dir")
        if [ -f "${dir}backup_info.json" ]; then
            backup_type=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4 2>/dev/null)
            backup_date=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1 2>/dev/null)
            collection_name=$(grep '"collection_name"' "${dir}backup_info.json" | cut -d'"' -f4 2>/dev/null)
            
            if [ "$backup_type" = "collection" ]; then
                echo "$dirname - 컬렉션: $collection_name ($backup_date)"
            else
                echo "$dirname - 전체 백업 ($backup_date)"
            fi
        fi
    fi
done
echo ""

# 백업 선택
read -p "복원할 백업 디렉토리 이름 입력: " backup_name

if [ -z "$backup_name" ]; then
    print_error "백업 이름을 입력해주세요."
    exit 1
fi

backup_path="$backup_dir/$backup_name"

if [ ! -d "$backup_path" ]; then
    print_error "백업을 찾을 수 없습니다: $backup_path"
    exit 1
fi

# 백업 정보 로드
if [ -f "$backup_path/backup_info.json" ]; then
    backup_type=$(grep '"backup_type"' "$backup_path/backup_info.json" | cut -d'"' -f4 2>/dev/null)
    collection_name=$(grep '"collection_name"' "$backup_path/backup_info.json" | cut -d'"' -f4 2>/dev/null)
    snapshot_name=$(grep '"snapshot_name"' "$backup_path/backup_info.json" | cut -d'"' -f4 2>/dev/null)
else
    print_error "백업 정보 파일을 찾을 수 없습니다."
    exit 1
fi

print_header "스냅샷 복원"

if [ "$backup_type" = "collection" ]; then
    # 컬렉션 백업 복원
    print_info "컬렉션 복원: $collection_name"
    
    # 스냅샷 파일 확인
    snapshot_file="$backup_path/${collection_name}_snapshot.tar"
    
    if [ ! -f "$snapshot_file" ]; then
        print_error "스냅샷 파일을 찾을 수 없습니다: $snapshot_file"
        exit 1
    fi
    
    # 기존 컬렉션 확인
    existing=$(curl -s "$API_URL/collections/$collection_name" 2>/dev/null)
    if echo "$existing" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        print_warning "컬렉션 '$collection_name'이(가) 이미 존재합니다."
        read -p "덮어쓰시겠습니까? (y/N): " confirm
        if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
            echo "복원이 취소되었습니다."
            exit 0
        fi
        
        # 기존 컬렉션 삭제
        print_info "기존 컬렉션 삭제 중..."
        curl -s -X DELETE "$API_URL/collections/$collection_name" > /dev/null
        sleep 2
    fi
    
    # 컬렉션 생성 (백업 정보에서 설정 가져오기)
    if [ -f "$backup_path/backup_info.json" ]; then
        config=$(jq '.collection_config' "$backup_path/backup_info.json" 2>/dev/null)
        if [ "$config" != "null" ] && [ "$config" != "{}" ]; then
            print_info "원본 설정으로 컬렉션 생성 중..."
            
            # vectors 설정 추출
            vectors_config=$(echo "$config" | jq '.params.vectors' 2>/dev/null)
            if [ "$vectors_config" != "null" ]; then
                create_data="{\"vectors\": $vectors_config}"
            else
                # 기본값 사용
                create_data='{"vectors": {"size": 384, "distance": "Cosine"}}'
            fi
            
            result=$(curl -s -X PUT "$API_URL/collections/$collection_name" \
                     -H "Content-Type: application/json" \
                     -d "$create_data")
            
            if ! echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
                print_warning "컬렉션 생성 실패, 기본 설정으로 재시도..."
                curl -s -X PUT "$API_URL/collections/$collection_name" \
                     -H "Content-Type: application/json" \
                     -d '{"vectors": {"size": 384, "distance": "Cosine"}}' > /dev/null
            fi
            sleep 2
        fi
    fi
    
    # 스냅샷 업로드
    print_info "스냅샷 업로드 중..."
    
    upload_result=$(curl -s -X POST \
        -H "Content-Type: application/octet-stream" \
        --data-binary "@$snapshot_file" \
        "$API_URL/collections/$collection_name/snapshots/upload?priority=snapshot")
    
    if echo "$upload_result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        print_success "컬렉션이 성공적으로 복원되었습니다: $collection_name"
        
        # 복원된 컬렉션 정보 표시
        echo ""
        print_section "복원된 컬렉션 정보"
        curl -s "$API_URL/collections/$collection_name" | jq '.result | {status, vectors_count, points_count}'
    else
        print_error "복원 실패"
        echo "$upload_result" | jq '.'
        exit 1
    fi
    
else
    # 전체 백업 복원
    print_info "전체 백업 복원"
    
    snapshot_file="$backup_path/full_snapshot.tar"
    
    if [ ! -f "$snapshot_file" ]; then
        print_error "스냅샷 파일을 찾을 수 없습니다: $snapshot_file"
        exit 1
    fi
    
    print_warning "전체 복원은 기존 데이터를 모두 덮어씁니다!"
    read -p "계속하시겠습니까? (y/N): " confirm
    if [ "$confirm" != "y" ] && [ "$confirm" != "Y" ]; then
        echo "복원이 취소되었습니다."
        exit 0
    fi
    
    print_info "스냅샷 업로드 중..."
    
    upload_result=$(curl -s -X POST \
        -H "Content-Type: application/octet-stream" \
        --data-binary "@$snapshot_file" \
        "$API_URL/snapshots")
    
    if echo "$upload_result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        print_success "전체 백업이 성공적으로 복원되었습니다!"
    else
        print_error "복원 실패"
        echo "$upload_result" | jq '.'
        exit 1
    fi
fi