#!/bin/bash

# 공통 함수 라이브러리
# Docker 데이터베이스 스크립트에서 사용하는 공통 기능들

# 색상 정의
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly CYAN='\033[0;36m'
readonly BOLD='\033[1m'
readonly NC='\033[0m' # No Color

# 아이콘 정의
readonly SUCCESS_ICON="✓"
readonly ERROR_ICON="✗"
readonly WARNING_ICON="⚠"
readonly INFO_ICON="ℹ"

# 전역 변수
SELECTED_BACKUP=""
SELECTED_BACKUP_TYPE=""

# 사용자 입력 받기 함수 (기본값 지원)
# 사용법: read_input "프롬프트" "기본값" "변수명" [password]
read_input() {
    local prompt="$1"
    local default="$2"
    local varname="$3"
    local is_password="${4:-false}"
    local input_value=""
    
    # 프롬프트 표시
    if [ -n "$default" ]; then
        echo -e -n "${CYAN}${prompt}${NC} [${YELLOW}${default}${NC}]: "
    else
        echo -e -n "${CYAN}${prompt}${NC}: "
    fi
    
    # 입력 받기
    if [ "$is_password" = "true" ]; then
        read -s input_value
        echo "" # 줄바꿈
    else
        read input_value
    fi
    
    # 기본값 처리
    if [ -z "$input_value" ] && [ -n "$default" ]; then
        eval "$varname='$default'"
    else
        eval "$varname='$input_value'"
    fi
}

# 사용자 확인 받기 함수
# 사용법: confirm "메시지" [기본값:y/N]
confirm() {
    local message="$1"
    local default="${2:-N}"
    local response=""
    
    if [ "$default" = "y" ] || [ "$default" = "Y" ]; then
        echo -e -n "${YELLOW}${message}${NC} (Y/n): "
    else
        echo -e -n "${YELLOW}${message}${NC} (y/N): "
    fi
    
    read response
    
    if [ -z "$response" ]; then
        response="$default"
    fi
    
    case "$response" in
        [yY]|[yY][eE][sS])
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# 성공 메시지 출력
print_success() {
    echo -e "${GREEN}${SUCCESS_ICON} $1${NC}"
}

# 에러 메시지 출력 및 종료
print_error() {
    echo -e "${RED}${ERROR_ICON} $1${NC}" >&2
    exit 1
}

# 경고 메시지 출력
print_warning() {
    echo -e "${YELLOW}${WARNING_ICON} $1${NC}"
}

# 정보 메시지 출력
print_info() {
    echo -e "${BLUE}${INFO_ICON} $1${NC}"
}

# 헤더 출력
print_header() {
    local title="$1"
    echo ""
    echo -e "${BOLD}${BLUE}=================================================${NC}"
    echo -e "${BOLD}${BLUE} $title${NC}"
    echo -e "${BOLD}${BLUE}=================================================${NC}"
    echo ""
}

# 섹션 헤더 출력
print_section() {
    local title="$1"
    echo ""
    echo -e "${BOLD}${title}${NC}"
    echo "$(printf '%*s' ${#title} | tr ' ' '-')"
}

# 컨테이너 실행 상태 확인
check_container() {
    local container_name="$1"
    
    if [ -z "$container_name" ]; then
        print_error "컨테이너 이름이 지정되지 않았습니다."
    fi
    
    if ! docker ps --format '{{.Names}}' | grep -q "^${container_name}$"; then
        print_error "${container_name} 컨테이너가 실행 중이지 않습니다!\n   먼저 서비스를 시작하세요: ./scripts/start.sh"
    fi
}

# .env 파일 로드 및 검증
load_env() {
    local service_dir="$1"
    local env_file="${service_dir}/.env"
    
    if [ ! -f "$env_file" ]; then
        print_error ".env 파일을 찾을 수 없습니다: $env_file"
    fi
    
    set -a
    source "$env_file"
    set +a
    
    print_info "환경 설정 로드 완료: $env_file"
}

# 유효성 검사 - 사용자명
validate_username() {
    local username="$1"
    
    if [ -z "$username" ]; then
        return 1
    fi
    
    # 영문자, 숫자, 언더스코어만 허용
    if [[ ! "$username" =~ ^[a-zA-Z][a-zA-Z0-9_]*$ ]]; then
        print_error "사용자명은 영문자로 시작하고 영문자, 숫자, 언더스코어만 포함할 수 있습니다."
    fi
    
    # 길이 제한 (1-30자)
    if [ ${#username} -gt 30 ]; then
        print_error "사용자명은 30자를 초과할 수 없습니다."
    fi
    
    return 0
}

# 유효성 검사 - 비밀번호 (개발 환경용 - 관대한 정책)
validate_password() {
    local password="$1"
    local min_length="${2:-1}"  # 개발 환경: 1자 이상만 요구
    
    # 빈 문자열 체크
    if [ -z "$password" ]; then
        print_error "비밀번호는 비어있을 수 없습니다."
        return 1
    fi
    
    # 최소 길이 확인 (개발 환경이므로 매우 관대하게)
    if [ ${#password} -lt $min_length ]; then
        print_error "비밀번호는 최소 ${min_length}자 이상이어야 합니다."
        return 1  # 버그 수정: 실제로 실패 반환
    fi
    
    return 0
}

# 유효성 검사 - 데이터베이스명
validate_database_name() {
    local dbname="$1"
    
    if [ -z "$dbname" ]; then
        return 1
    fi
    
    # 영문자, 숫자, 언더스코어만 허용
    if [[ ! "$dbname" =~ ^[a-zA-Z][a-zA-Z0-9_]*$ ]]; then
        print_error "데이터베이스명은 영문자로 시작하고 영문자, 숫자, 언더스코어만 포함할 수 있습니다."
    fi
    
    # 길이 제한 (1-64자)
    if [ ${#dbname} -gt 64 ]; then
        print_error "데이터베이스명은 64자를 초과할 수 없습니다."
    fi
    
    return 0
}

# 진행률 표시
show_progress() {
    local current="$1"
    local total="$2"
    local message="$3"
    local percent=$((current * 100 / total))
    
    printf "\r${BLUE}[%3d%%]${NC} %s" "$percent" "$message"
    
    if [ "$current" -eq "$total" ]; then
        echo ""
    fi
}

# 스피너 애니메이션
show_spinner() {
    local pid=$1
    local message="$2"
    local delay=0.1
    local spinstr='|/-\'
    
    while [ "$(ps a | awk '{print $1}' | grep $pid)" ]; do
        local temp=${spinstr#?}
        printf " [%c] %s" "$spinstr" "$message"
        local spinstr=$temp${spinstr%"$temp"}
        sleep $delay
        printf "\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b\b"
    done
    printf "    \b\b\b\b"
}

# 대화형 메뉴 선택
select_menu() {
    local title="$1"
    shift
    local options=("$@")
    local choice=""
    
    echo -e "${BOLD}${title}${NC}"
    echo ""
    
    for i in "${!options[@]}"; do
        echo "  $((i+1)). ${options[$i]}"
    done
    
    echo ""
    read_input "선택하세요 (1-${#options[@]})" "" choice
    
    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#options[@]}" ]; then
        echo "$((choice-1))"
        return 0
    else
        print_error "잘못된 선택입니다."
        return 1
    fi
}

# 파일 크기를 사람이 읽기 쉬운 형태로 변환
human_readable_size() {
    local size="$1"
    local units=("B" "KB" "MB" "GB" "TB")
    local unit=0
    
    while [ "$size" -gt 1024 ] && [ "$unit" -lt 4 ]; do
        size=$((size / 1024))
        unit=$((unit + 1))
    done
    
    echo "${size}${units[$unit]}"
}

# 타임스탬프 생성
generate_timestamp() {
    date +%Y%m%d_%H%M%S
}

# 로그 파일 경로 생성
get_log_path() {
    local service="$1"
    local operation="$2"
    local timestamp="${3:-$(generate_timestamp)}"
    
    echo "./logs/${service}_${operation}_${timestamp}.log"
}

# 백업 디렉토리 생성
create_backup_dir() {
    local service="$1"
    local target="$2"
    local timestamp="${3:-$(generate_timestamp)}"
    local backup_dir="./dump/${timestamp}_${target}"
    
    mkdir -p "$backup_dir"
    echo "$backup_dir"
}

# 대화형 사용자 정보 수집
collect_user_info() {
    local service_type="$1"  # oracle, mariadb, postgres, tibero
    local default_user="$2"
    local default_password="$3"
    local default_database="$4"
    
    print_section "사용자 정보 입력"
    
    local username=""
    local password=""
    local database=""
    
    # 사용자명 입력
    while true; do
        read_input "사용자명" "$default_user" username
        if validate_username "$username"; then
            break
        fi
    done
    
    # 비밀번호 입력
    while true; do
        read_input "비밀번호" "$default_password" password "true"
        if validate_password "$password"; then
            break
        fi
    done
    
    # 데이터베이스명 입력 (Oracle은 제외)
    if [ "$service_type" != "oracle" ]; then
        while true; do
            read_input "데이터베이스명" "$default_database" database
            if validate_database_name "$database"; then
                break
            fi
        done
    fi
    
    # 결과 출력 (전역 변수에 저장)
    USER_INPUT_USERNAME="$username"
    USER_INPUT_PASSWORD="$password"
    USER_INPUT_DATABASE="$database"
    
    print_info "입력 완료 - 사용자명: $username, 데이터베이스: ${database:-'N/A'}"
}

# 스크립트 초기화
init_script() {
    local script_name="$1"
    local service_dir="$2"
    
    # 전역 변수 초기화
    USER_INPUT_USERNAME=""
    USER_INPUT_PASSWORD=""
    USER_INPUT_DATABASE=""
    
    print_header "$script_name"
    
    if [ -n "$service_dir" ]; then
        load_env "$service_dir"
    fi
}

# 완료 메시지 출력
print_completion() {
    local service="$1"
    local operation="$2"
    local details="$3"
    
    echo ""
    print_success "$service $operation 완료!"
    
    if [ -n "$details" ]; then
        echo ""
        echo -e "${BLUE}상세 정보:${NC}"
        echo "$details"
    fi
}

# ============================================================================
# 고급 메뉴 및 선택 함수들
# ============================================================================

# 취소 가능한 대화형 메뉴 선택
select_menu_with_cancel() {
    local title="$1"
    shift
    local options=("$@")
    local choice=""
    
    while true; do
        echo ""
        echo -e "${BOLD}${title}${NC}"
        echo ""
        
        for i in "${!options[@]}"; do
            echo "  $((i+1)). ${options[$i]}"
        done
        echo "  0. 취소"
        
        echo ""
        read_input "선택하세요 (0-${#options[@]})" "" choice
        
        # 취소 선택
        if [ "$choice" = "0" ] || [ "$choice" = "q" ] || [ "$choice" = "quit" ]; then
            echo "작업이 취소되었습니다."
            return 255
        fi
        
        # 유효한 선택인지 확인
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#options[@]}" ]; then
            echo "$((choice-1))"
            return 0
        else
            print_warning "잘못된 선택입니다. 다시 선택해주세요."
        fi
    done
}

# 백업 목록 표시 및 선택
select_backup() {
    local backup_dir="$1"
    local service_name="${2:-Database}"
    local backup_filename="${3:-backup.sql.gz}"
    
    if [ ! -d "$backup_dir" ]; then
        print_error "백업 디렉토리가 존재하지 않습니다: $backup_dir"
        return 1
    fi
    
    local backups=()
    local backup_info=()
    
    # 백업 목록 수집
    for dir in "$backup_dir"/*/; do
        if [ -d "$dir" ] && [ -f "${dir}backup_info.json" ] && [ -f "${dir}${backup_filename}" ]; then
            local dirname=$(basename "$dir")
            local file_size=$(ls -lh "${dir}${backup_filename}" | awk '{print $5}')
            
            # 정보 추출 (database 또는 schema 필드 자동 감지)
            local db_info=""
            db_info=$(grep '"database"' "${dir}backup_info.json" | cut -d'"' -f4 2>/dev/null)
            if [ -z "$db_info" ]; then
                db_info=$(grep '"schema"' "${dir}backup_info.json" | cut -d'"' -f4 2>/dev/null)
            fi
            if [ -z "$db_info" ]; then
                db_info=$(grep '"username"' "${dir}backup_info.json" | cut -d'"' -f4 2>/dev/null)
            fi
            db_info="${db_info:-Unknown}"
            
            local date=$(grep '"backup_date"' "${dir}backup_info.json" | cut -d'"' -f4 | cut -d'T' -f1 2>/dev/null || echo "Unknown")
            local type=$(grep '"backup_type"' "${dir}backup_info.json" | cut -d'"' -f4 2>/dev/null || echo "schema")
            
            backups+=("$dirname")
            backup_info+=("[$type] $db_info - $date ($file_size)")
        fi
    done 2>/dev/null
    
    if [ ${#backups[@]} -eq 0 ]; then
        print_warning "사용 가능한 백업이 없습니다."
        return 1
    fi
    
    # 백업 선택 메뉴
    local menu_options=()
    for i in "${!backups[@]}"; do
        menu_options+=("${backup_info[$i]}")
    done
    menu_options+=("외부 파일에서 복원")
    
    # 메뉴 표시 및 선택 (서브쉘 없이)
    select_menu_with_cancel "$service_name 백업 선택" "${menu_options[@]}"
    local selected_index=$?
    
    if [ $selected_index -eq 255 ]; then  # 취소
        return 1
    fi
    
    # 외부 파일 선택
    if [ "$selected_index" -eq "${#backups[@]}" ]; then
        read_input "백업 파일 경로" "" SELECTED_BACKUP
        
        if [ ! -f "$SELECTED_BACKUP" ]; then
            print_error "파일이 존재하지 않습니다: $SELECTED_BACKUP"
            return 1
        fi
    else
        SELECTED_BACKUP="${backup_dir}/${backups[$selected_index]}"
    fi
    
    return 0
}

# 필수 파라미터 검증
require_param() {
    local param_name="$1"
    local param_value="$2"
    local prompt_message="${3:-$param_name 입력}"
    local is_password="${4:-false}"
    
    if [ -z "$param_value" ]; then
        print_warning "필수 파라미터가 누락되었습니다: $param_name"
        
        local input_value=""
        read_input "$prompt_message" "" input_value "$is_password"
        
        if [ -z "$input_value" ]; then
            print_error "$param_name는(은) 필수 입력값입니다."
            return 1
        fi
        
        echo "$input_value"
        return 0
    fi
    
    echo "$param_value"
    return 0
}

# 대화형 모드 감지
is_interactive_mode() {
    local param_count="$1"
    
    # 파라미터가 없으면 대화형 모드
    if [ "$param_count" -eq 0 ]; then
        return 0
    fi
    
    return 1
}

# 백업 타입 선택 메뉴
select_backup_type() {
    local service_type="$1"  # oracle, mariadb, postgres, tibero
    local default_user="$2"
    
    case "$service_type" in
        oracle)
            local options=(
                "기본 스키마 백업 (${default_user})"
                "전체 데이터베이스 백업"
                "특정 스키마 백업"
                "백업 목록 보기"
            )
            ;;
        mariadb|postgres)
            local options=(
                "기본 사용자 백업 (${default_user})"
                "특정 사용자 백업"
                "백업 목록 보기"
            )
            ;;
        tibero)
            local options=(
                "기본 사용자 백업 (${default_user})"
                "전체 데이터베이스 백업"
                "특정 사용자 백업"
                "백업 목록 보기"
            )
            ;;
    esac
    
    select_menu_with_cancel "백업 타입 선택" "${options[@]}"
    SELECTED_BACKUP_TYPE=$?
    return $SELECTED_BACKUP_TYPE
}

# 스키마/사용자 목록 조회 (Oracle/Tibero용)
get_schema_list() {
    local container_name="$1"
    local service_type="$2"  # oracle, tibero
    local sys_password="$3"
    local connection_string="$4"
    
    case "$service_type" in
        oracle)
            docker exec "$container_name" bash -l -c "
                echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME NOT IN ('SYS','SYSTEM','ANONYMOUS','APEX_030200','APEX_PUBLIC_USER','APPQOSSYS','CTXSYS','DBSNMP','DIP','FLOWS_FILES','HR','MDSYS','ORACLE_OCM','OUTLN','OWBSYS','OWBSYS_AUDIT','SCOTT','TSMSYS','XDB','XS\\\$NULL') ORDER BY USERNAME;\" | \
                sqlplus -s sys/${sys_password}@${connection_string} as sysdba | \
                grep -E '^[A-Z]' | head -20
            " 2>/dev/null
            ;;
        tibero)
            docker exec "$container_name" su - tibero -c "
                echo \"SELECT USERNAME FROM DBA_USERS WHERE USERNAME NOT IN ('SYS','SYSTEM','PUBLIC','TIBERO') ORDER BY USERNAME;\" | \
                tbsql -s sys/tibero | \
                grep -E '^[A-Z]' | head -20
            " 2>/dev/null
            ;;
    esac
}

# 서비스별 접속 정보 생성
generate_connection_info() {
    local service_type="$1"
    local host="$2"
    local port="$3"
    local username="$4"
    local password="$5"
    local database="$6"
    local container_name="$7"
    
    case "$service_type" in
        oracle)
            echo "호스트: $host
포트: $port
SID: ${ORACLE_SID:-XE}
서비스명: ${ORACLE_SERVICE_NAME:-XE}
사용자: $username
비밀번호: $password

접속 방법:
1. SQL*Plus: ./scripts/cli.sh sql $username $password
2. SQL Developer: jdbc:oracle:thin:@$host:$port:${ORACLE_SID:-XE}
3. DBeaver: jdbc:oracle:thin:@$host:$port/${ORACLE_SERVICE_NAME:-XE}"
            ;;
        mariadb)
            echo "호스트: $host
포트: $port
사용자: $username
비밀번호: $password
데이터베이스: $database

접속 방법:
1. 컨테이너 내부: docker exec -it $container_name mariadb -u$username -p$password $database
2. 호스트에서: mariadb -h127.0.0.1 -P$port -u$username -p$password $database
3. CLI 도구: ./scripts/cli.sh sql $username $database"
            ;;
        postgres)
            echo "호스트: $host
포트: $port
사용자: $username
비밀번호: $password
데이터베이스: $database

접속 방법:
1. 컨테이너 내부: docker exec -it $container_name psql -U $username -d $database
2. 호스트에서: psql -h $host -p $port -U $username -d $database
3. CLI 도구: ./scripts/cli.sh sql $username $database"
            ;;
        tibero)
            echo "호스트: $host
포트: $port
사용자: $username
비밀번호: $password

접속 방법:
1. 컨테이너 내부: docker exec -it -u root $container_name su - tibero -c \"tbsql $username/$password\"
2. 호스트에서: tbsql $username/$password@$host:$port
3. CLI 도구: ./scripts/cli.sh sql $username $password"
            ;;
    esac
}

# 안전한 종료 (사용자 확인)
safe_exit() {
    local message="${1:-작업을 종료하시겠습니까?}"
    local default="${2:-y}"
    
    if confirm "$message" "$default"; then
        echo "작업이 종료되었습니다."
        exit 0
    fi
    
    return 1
}