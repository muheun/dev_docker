#!/bin/bash

# Tibero 서비스 시작 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo "오류: .env 파일을 찾을 수 없습니다."
    exit 1
fi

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
    local dir=$1
    local uid=${SERVICE_UID:-1000}
    local gid=${SERVICE_GID:-1000}
    
    # Windows에서는 권한 설정 건너뛰기
    if [ "$(detect_os)" = "windows" ]; then
        return
    fi
    
    if [ -d "$dir" ]; then
        echo "디렉토리 권한 확인 중: $dir"
        if command -v stat >/dev/null 2>&1; then
            current_owner=$(stat -c "%u" "$dir" 2>/dev/null || stat -f "%u" "$dir" 2>/dev/null)
        else
            current_owner=$(ls -ldn "$dir" | awk '{print $3}')
        fi
        
        if [ "$current_owner" != "$uid" ]; then
            echo "권한 수정 필요 (현재: $current_owner, 필요: $uid)"
            if command -v sudo >/dev/null 2>&1; then
                if sudo chown -R $uid:$gid "$dir"; then
                    echo "권한 설정 완료"
                else
                    echo "경고: 권한 설정 실패. sudo 권한이 필요합니다."
                    echo "수동으로 실행: sudo chown -R $uid:$gid $dir"
                fi
            else
                echo "경고: sudo가 설치되지 않았습니다."
                echo "root로 실행하거나: chown -R $uid:$gid $dir"
            fi
        else
            echo "권한 정상 (UID: $uid)"
        fi
    fi
}

# 디렉토리 생성
echo "필요한 디렉토리 생성 중..."
cd "$SERVICE_DIR"
mkdir -p data init dump tmp

# 권한 설정
set_permissions "data"
set_permissions "dump"
set_permissions "tmp"

# 라이센스 확인
if [ ! -f "$SERVICE_DIR/license/license.xml" ]; then
    echo "경고: license/license.xml 파일이 없습니다. Tibero 라이센스가 필요합니다."
fi

# 네트워크 생성 (없으면)
echo "Docker 네트워크 확인 중..."
NETWORK=${NETWORK_NAME:-dev-network}
if ! docker network ls --format "{{.Name}}" | grep -q "^${NETWORK}$"; then
    echo "${NETWORK} 생성 중..."
    docker network create ${NETWORK} 2>/dev/null || true
else
    echo "${NETWORK} 이미 존재"
fi

# Docker Compose 실행
echo "Tibero 서비스 시작 중..."
cd "$SERVICE_DIR"
docker-compose up -d

echo "서비스가 시작되었습니다."
echo ""
echo "=== 다음 단계 ==="
echo "1. 초기화 (첫 실행 시): ./scripts/1.init.sh"
echo "2. 사용자 생성: ./scripts/2.create-user.sh"
echo "3. SQL 접속: ./scripts/cli.sh sql"
echo ""
echo "상태 확인: docker-compose ps"