#!/bin/bash

# Qdrant CLI 헬퍼 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$SERVICE_DIR")"

# common.sh 로드
source "$PROJECT_ROOT/_lib/common.sh"

# .env 파일 로드
load_env "$SERVICE_DIR"

# 컨테이너 실행 상태 확인
check_container "$CONTAINER_NAME"

# API 엔드포인트 설정
API_URL="http://localhost:${REST_PORT:-16333}"
API_HEADER=""
if [ -n "$API_KEY" ]; then
    API_HEADER="api-key: $API_KEY"
fi

# curl 옵션 설정
CURL_OPTS="-s"
if [ -n "$API_HEADER" ]; then
    CURL_OPTS="$CURL_OPTS -H '$API_HEADER'"
fi

# ============================================================================
# 헬퍼 함수들
# ============================================================================

# API 요청 실행
api_request() {
    local method="$1"
    local endpoint="$2"
    local data="$3"
    
    local cmd="curl -s -X $method"
    
    if [ -n "$API_KEY" ]; then
        cmd="$cmd -H 'api-key: $API_KEY'"
    fi
    
    if [ -n "$data" ]; then
        cmd="$cmd -H 'Content-Type: application/json' -d '$data'"
    fi
    
    cmd="$cmd $API_URL$endpoint"
    
    eval $cmd
}

# 상태 확인
check_status() {
    print_header "Qdrant 서비스 상태"
    
    # 헬스 체크
    local health=$(api_request GET "/readyz")
    if [[ "$health" == *"ready"* ]]; then
        print_success "서비스 상태: 정상"
    else
        print_error "서비스 상태: 비정상"
        exit 1
    fi
    
    # 클러스터 정보
    echo ""
    print_section "클러스터 정보"
    api_request GET "/cluster" | jq '.'
    
    # 컬렉션 수
    echo ""
    local collections=$(api_request GET "/collections" | jq '.result.collections | length' 2>/dev/null)
    print_info "컬렉션 수: ${collections:-0}개"
}

# 컬렉션 목록
list_collections() {
    print_header "컬렉션 목록"
    
    local result=$(api_request GET "/collections")
    local collections=$(echo "$result" | jq -r '.result.collections[]?.name' 2>/dev/null)
    
    if [ -z "$collections" ]; then
        print_warning "컬렉션이 없습니다."
        echo ""
        print_info "새 컬렉션 생성: $0 create <collection_name>"
    else
        echo "$result" | jq '.result.collections[] | {name, status, vectors_count, points_count}' 2>/dev/null
    fi
}

# 컬렉션 생성
create_collection() {
    local name="$1"
    local size="${2:-384}"  # 기본 벡터 차원: 384
    local distance="${3:-Cosine}"  # 기본 거리 메트릭: Cosine
    
    if [ -z "$name" ]; then
        read_input "컬렉션 이름" "" name
        if [ -z "$name" ]; then
            print_error "컬렉션 이름은 필수입니다."
            exit 1
        fi
    fi
    
    print_header "컬렉션 생성: $name"
    
    # 벡터 차원 입력
    if [ "$size" = "384" ]; then
        read_input "벡터 차원 (임베딩 크기)" "384" size
    fi
    
    # 거리 메트릭 선택
    if [ "$distance" = "Cosine" ]; then
        echo ""
        print_info "거리 메트릭 선택:"
        echo "  1. Cosine (기본, 텍스트 임베딩에 적합)"
        echo "  2. Euclidean (유클리드 거리)"
        echo "  3. Dot (내적, 정규화된 벡터용)"
        echo ""
        read_input "선택 (1-3)" "1" choice
        
        case "$choice" in
            2) distance="Euclid" ;;
            3) distance="Dot" ;;
            *) distance="Cosine" ;;
        esac
    fi
    
    # 컬렉션 생성 요청
    local data="{
        \"vectors\": {
            \"size\": $size,
            \"distance\": \"$distance\"
        }
    }"
    
    print_info "컬렉션 생성 중..."
    local result=$(api_request PUT "/collections/$name" "$data")
    
    if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        print_success "컬렉션이 생성되었습니다!"
        echo ""
        print_section "컬렉션 정보"
        echo "이름: $name"
        echo "벡터 차원: $size"
        echo "거리 메트릭: $distance"
    else
        print_error "컬렉션 생성 실패"
        echo "$result" | jq '.'
    fi
}

# 컬렉션 삭제
delete_collection() {
    local name="$1"
    
    if [ -z "$name" ]; then
        # 컬렉션 목록 표시 후 선택
        local collections=$(api_request GET "/collections" | jq -r '.result.collections[]?.name' 2>/dev/null)
        
        if [ -z "$collections" ]; then
            print_warning "삭제할 컬렉션이 없습니다."
            exit 0
        fi
        
        echo "삭제할 컬렉션 선택:"
        select name in $collections "취소"; do
            if [ "$name" = "취소" ] || [ -z "$name" ]; then
                echo "취소되었습니다."
                exit 0
            fi
            break
        done
    fi
    
    if confirm "정말로 '$name' 컬렉션을 삭제하시겠습니까?" "N"; then
        print_info "컬렉션 삭제 중..."
        local result=$(api_request DELETE "/collections/$name")
        
        if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
            print_success "컬렉션이 삭제되었습니다: $name"
        else
            print_error "컬렉션 삭제 실패"
            echo "$result" | jq '.'
        fi
    else
        echo "취소되었습니다."
    fi
}

# 컬렉션 정보
get_collection_info() {
    local name="$1"
    
    if [ -z "$name" ]; then
        read_input "컬렉션 이름" "" name
        if [ -z "$name" ]; then
            print_error "컬렉션 이름은 필수입니다."
            exit 1
        fi
    fi
    
    print_header "컬렉션 정보: $name"
    
    local result=$(api_request GET "/collections/$name")
    
    if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        echo "$result" | jq '.result'
    else
        print_error "컬렉션 정보 조회 실패"
        echo "$result" | jq '.'
    fi
}

# 벡터 검색 테스트
test_search() {
    local collection="$1"
    
    if [ -z "$collection" ]; then
        read_input "컬렉션 이름" "" collection
        if [ -z "$collection" ]; then
            print_error "컬렉션 이름은 필수입니다."
            exit 1
        fi
    fi
    
    print_header "벡터 검색 테스트"
    
    # 컬렉션 정보 확인
    local info=$(api_request GET "/collections/$collection")
    local vector_size=$(echo "$info" | jq '.result.config.params.vectors.size' 2>/dev/null)
    
    if [ -z "$vector_size" ] || [ "$vector_size" = "null" ]; then
        print_error "컬렉션이 존재하지 않습니다: $collection"
        exit 1
    fi
    
    print_info "테스트 벡터 생성 중... (차원: $vector_size)"
    
    # 랜덤 벡터 생성 (정규화된 값)
    local vector="["
    for ((i=0; i<$vector_size; i++)); do
        if [ $i -gt 0 ]; then
            vector="$vector,"
        fi
        # -1.0 ~ 1.0 사이의 랜덤 값
        local val=$(awk -v seed=$RANDOM 'BEGIN{srand(seed); printf "%.6f", (rand()*2)-1}')
        vector="$vector$val"
    done
    vector="$vector]"
    
    # 검색 요청
    local data="{
        \"vector\": $vector,
        \"limit\": 5
    }"
    
    print_info "검색 실행 중..."
    local result=$(api_request POST "/collections/$collection/points/search" "$data")
    
    if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        local count=$(echo "$result" | jq '.result | length')
        print_success "검색 완료 (결과: ${count}개)"
        echo ""
        echo "$result" | jq '.result'
    else
        print_warning "검색 결과가 없거나 오류가 발생했습니다."
        echo "$result" | jq '.'
    fi
}

# 웹 UI 정보
show_web_ui() {
    print_header "Qdrant 웹 UI"
    
    local url="http://localhost:${REST_PORT:-16333}/dashboard"
    
    print_success "웹 UI URL: $url"
    echo ""
    print_info "웹 UI 기능:"
    echo "  • 컬렉션 관리 (생성, 삭제, 수정)"
    echo "  • 벡터 검색 및 필터링"
    echo "  • 포인트 데이터 조회 및 편집"
    echo "  • 클러스터 상태 모니터링"
    echo "  • API 플레이그라운드"
    
    if [ -n "$API_KEY" ]; then
        echo ""
        print_warning "API 키 설정됨: 웹 UI 접속 시 API 키 입력 필요"
        echo "API 키: $API_KEY"
    fi
    
    # 브라우저 열기 제안
    echo ""
    if confirm "브라우저에서 열까요?" "Y"; then
        case "$(uname -s)" in
            Darwin*) open "$url" ;;
            Linux*) xdg-open "$url" 2>/dev/null || print_warning "브라우저를 자동으로 열 수 없습니다." ;;
            *) print_warning "브라우저를 자동으로 열 수 없습니다." ;;
        esac
    fi
}

# 메인 도움말
show_help() {
    print_header "Qdrant CLI 도움말"
    
    echo "사용법: $0 <command> [options]"
    echo ""
    echo "명령어:"
    echo "  status              - Qdrant 서비스 상태 확인"
    echo "  collections         - 컬렉션 목록 조회"
    echo "  create [name]       - 새 컬렉션 생성"
    echo "  delete [name]       - 컬렉션 삭제"
    echo "  info [name]         - 컬렉션 상세 정보"
    echo "  search [collection] - 벡터 검색 테스트"
    echo "  backup              - 전체 스냅샷 백업"
    echo "  restore [timestamp] - 스냅샷에서 복원"
    echo "  web                 - 웹 UI 정보 표시"
    echo "  help                - 이 도움말 표시"
    echo ""
    echo "예제:"
    echo "  $0 status                    # 서비스 상태 확인"
    echo "  $0 create my-vectors         # 'my-vectors' 컬렉션 생성"
    echo "  $0 collections               # 모든 컬렉션 목록"
    echo "  $0 search my-vectors         # 검색 테스트"
    echo "  $0 backup                     # 전체 백업 생성"
    echo "  $0 restore [timestamp]       # 백업 복원"
    echo ""
    print_info "웹 UI: http://localhost:${REST_PORT:-16333}"
}

# ============================================================================
# 메인 실행
# ============================================================================

case "$1" in
    status)
        check_status
        ;;
    collections|list)
        list_collections
        ;;
    create)
        create_collection "$2" "$3" "$4"
        ;;
    delete|remove)
        delete_collection "$2"
        ;;
    info|describe)
        get_collection_info "$2"
        ;;
    search|test)
        test_search "$2"
        ;;
    backup)
        exec "$SCRIPT_DIR/backup.sh"
        ;;
    restore)
        exec "$SCRIPT_DIR/restore.sh" "$2"
        ;;
    web|ui|dashboard)
        show_web_ui
        ;;
    help|--help|-h|"")
        show_help
        ;;
    *)
        print_error "알 수 없는 명령어: $1"
        echo ""
        show_help
        exit 1
        ;;
esac