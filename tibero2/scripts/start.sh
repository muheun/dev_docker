#!/bin/bash

# Tibero 서비스 시작 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
fi

# 서비스별 필요한 UID:GID 정의
TIBERO_UID=${SERVICE_UID:-1000}
TIBERO_GID=${SERVICE_GID:-1000}

# OS 감지
detect_os() {
    case "$(uname -s)" in
        Linux*)     echo "linux" ;;
        Darwin*)    echo "mac" ;;
        CYGWIN*|MINGW*|MSYS*) echo "windows" ;;
        *)          echo "unknown" ;;
    esac
}

# 권한 설정 함수
set_permissions() {
    local service=$1
    local data_dir=$2
    local uid=$3
    
    # Windows(WSL 포함)에서는 권한 설정 건너뛰기
    if [ "$(detect_os)" = "windows" ] || [ -n "$WSL_DISTRO_NAME" ] || [ -n "$WSLENV" ]; then
        return
    fi
    
    if [ -d "$data_dir" ]; then
        echo "[$service] data 디렉토리 권한 확인 중..."
        # Linux와 macOS 둘 다 지원
        if command -v stat >/dev/null 2>&1; then
            # Linux의 경우
            current_owner=$(stat -c "%u" "$data_dir" 2>/dev/null || stat -f "%u" "$data_dir" 2>/dev/null)
        else
            current_owner=$(ls -ldn "$data_dir" | awk '{print $3}')
        fi
        
        if [ "$current_owner" != "$uid" ]; then
            echo "[$service] 권한 수정 필요 (현재: $current_owner, 필요: $uid)"
            # sudo 사용 가능 여부 확인
            if command -v sudo >/dev/null 2>&1; then
                if sudo chown -R $uid:$uid "$data_dir"; then
                    echo "[$service] 권한 설정 완료"
                else
                    echo "[$service] 경고: 권한 설정 실패. sudo 권한이 필요합니다."
                    echo "[$service] 수동으로 실행: sudo chown -R $uid:$uid $data_dir"
                fi
            else
                echo "[$service] 경고: sudo가 설치되지 않았습니다."
                echo "[$service] root로 실행하거나 다음 명령을 수동으로 실행하세요:"
                echo "[$service] chown -R $uid:$uid $data_dir"
            fi
        else
            echo "[$service] 권한 정상 (UID: $uid)"
        fi
    fi
}

echo "Tibero 디렉토리 생성 중..."
cd "$SERVICE_DIR"
mkdir -p data init dump tmp

# 권한 설정
cd "$SERVICE_DIR"
set_permissions "Tibero" "data" "$TIBERO_UID"
set_permissions "Tibero" "dump" "$TIBERO_UID"
set_permissions "Tibero" "tmp" "$TIBERO_UID"

# 라이센스 확인
if [ ! -f "$SERVICE_DIR/license/license.xml" ]; then
    echo ""
    echo "=================================================="
    echo "경고: license/license.xml 파일이 없습니다."
    echo "Tibero를 사용하려면 유효한 라이센스가 필요합니다."
    echo "=================================================="
    echo ""
fi

# 네트워크 생성 (없으면)
echo "Docker 네트워크 확인 중..."
NETWORK=${NETWORK_NAME:-dev-network}
if ! docker network ls --format "{{.Name}}" | grep -q "^${NETWORK}$"; then
    echo "${NETWORK} 네트워크 생성 중..."
    docker network create ${NETWORK} 2>/dev/null || true
else
    echo "${NETWORK} 네트워크 이미 존재"
fi

# Docker Compose 실행
echo "Tibero 서비스 시작 중..."
cd "$SERVICE_DIR"
docker-compose up -d

echo ""
echo "서비스가 시작되었습니다."
echo ""
echo "=== 다음 단계 ==="
echo "1. 초기화 (첫 실행 시): ./scripts/1.init.sh"
echo "2. 사용자 생성: ./scripts/2.create-user.sh"
echo "3. SQL 접속: ./scripts/cli.sh sql"
echo "4. 상태 확인: ./scripts/cli.sh status"
echo ""
echo "컨테이너 상태: docker-compose ps"