#!/bin/bash

# Oracle 서비스 시작 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"

# 공통 함수 라이브러리 로드
if [ -f "$PROJECT_ROOT/_lib/common.sh" ]; then
    source "$PROJECT_ROOT/_lib/common.sh"
else
    # 색상 정의 (fallback)
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    NC='\033[0m' # No Color
fi

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo -e "${RED}오류: .env 파일을 찾을 수 없습니다.${NC}"
    exit 1
fi

# 옵션 파싱: --rebuild/-r, --no-rebuild 또는 환경변수 REBUILD_IMAGE/ALWAYS_REBUILD
REBUILD_IMAGE="${REBUILD_IMAGE:-false}"
ALWAYS_REBUILD="${ALWAYS_REBUILD:-false}"
for arg in "$@"; do
    case "$arg" in
        --rebuild|-r)
            REBUILD_IMAGE="true"
            ;;
        --no-rebuild)
            REBUILD_IMAGE="false"
            ALWAYS_REBUILD="false"
            ;;
    esac
done

echo -e "${GREEN}Oracle 서비스를 시작합니다...${NC}"

# 네트워크 존재 확인 및 생성
if ! docker network ls | grep -q "${NETWORK_NAME}"; then
    echo -e "${YELLOW}네트워크 ${NETWORK_NAME}을 생성합니다...${NC}"
    docker network create ${NETWORK_NAME}
fi

# 이미지 존재 확인
if ! docker images --format '{{.Repository}}:{{.Tag}}' | grep -q "dev-oracle1-custom:latest"; then
    echo -e "${YELLOW}dev-oracle1-custom 이미지를 찾을 수 없습니다. 이미지를 빌드합니다...${NC}"
    echo -e "${BLUE}이미지 빌드는 5-10분 정도 소요됩니다...${NC}"
    cd "$SERVICE_DIR"
    if ! docker build -t dev-oracle1-custom .; then
        echo -e "${RED}✗ 이미지 빌드 실패${NC}"
        exit 1
    fi
    echo -e "${GREEN}✓ 이미지 빌드 완료${NC}"
fi

# docker compose 명령 자동 감지
DOCKER_COMPOSE="docker compose"
if ! docker compose version >/dev/null 2>&1; then
    if command -v docker-compose >/dev/null 2>&1; then
        DOCKER_COMPOSE="docker-compose"
    fi
fi

# 최신 이미지 재빌드 옵션 처리
if [ "${ALWAYS_REBUILD}" = "true" ] || [ "${REBUILD_IMAGE}" = "true" ]; then
    if docker images --format '{{.Repository}}:{{.Tag}}' | grep -q "dev-oracle1-custom:latest"; then
        echo -e "${BLUE}이미지를 최신 상태로 재빌드합니다...${NC}"
        cd "$SERVICE_DIR"
        if ! ${DOCKER_COMPOSE} build --pull oracle; then
            echo -e "${RED}✗ 이미지 재빌드 실패${NC}"
            exit 1
        fi
        echo -e "${GREEN}✓ 이미지 재빌드 완료${NC}"
    fi
fi

# 컨테이너가 이미 실행 중인지 확인
if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${YELLOW}${CONTAINER_NAME}가 이미 실행 중입니다. 상태 확인 및 설정을 계속 진행합니다.${NC}"
    ALREADY_RUNNING=true
fi

# 컨테이너가 중지되어 있는지 확인(이미 실행 중이 아닌 경우에만)
if [ "${ALREADY_RUNNING}" != "true" ] && docker ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${BLUE}중지된 ${CONTAINER_NAME}를 시작합니다...${NC}"
    docker start ${CONTAINER_NAME}
else
    # 새로운 컨테이너 시작
    echo -e "${BLUE}새로운 Oracle 컨테이너를 생성합니다...${NC}"
    
    # Named Volume 확인 및 삭제 옵션
    if docker volume ls --format '{{.Name}}' | grep -q "^oracle_data$"; then
        echo ""
        echo -e "${YELLOW}⚠️  기존 Oracle 데이터 볼륨이 존재합니다.${NC}"
        echo -e "${YELLOW}이 볼륨을 삭제하고 새로 시작하시겠습니까?${NC}"
        echo -e "${RED}경고: 볼륨을 삭제하면 모든 기존 데이터가 영구적으로 삭제됩니다!${NC}"
        echo ""
        
        if command -v confirm >/dev/null 2>&1; then
            # 공통 함수 사용
            if confirm "Oracle 데이터 볼륨을 삭제하시겠습니까?" "N"; then
                echo -e "${RED}Oracle 데이터 볼륨을 삭제합니다...${NC}"
                if docker volume rm oracle_data 2>/dev/null; then
                    echo -e "${GREEN}✓ 볼륨이 삭제되었습니다. 새로 설치합니다.${NC}"
                else
                    echo -e "${RED}✗ 볼륨 삭제 실패${NC}"
                    exit 1
                fi
            else
                echo -e "${BLUE}기존 볼륨을 유지합니다.${NC}"
            fi
        else
            # Fallback: 직접 구현
            read -p "볼륨 삭제 (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                echo -e "${RED}Oracle 데이터 볼륨을 삭제합니다...${NC}"
                if docker volume rm oracle_data 2>/dev/null; then
                    echo -e "${GREEN}✓ 볼륨이 삭제되었습니다. 새로 설치합니다.${NC}"
                else
                    echo -e "${RED}✗ 볼륨 삭제 실패${NC}"
                    exit 1
                fi
            else
                echo -e "${BLUE}기존 볼륨을 유지합니다.${NC}"
            fi
        fi
        echo ""
    fi
    
    echo -e "${YELLOW}주의: Oracle Database 초기 설정에 10-15분 정도 소요됩니다.${NC}"
    cd "$SERVICE_DIR"
    ${DOCKER_COMPOSE} up -d
fi

# 시작 확인
echo ""
echo -e "${BLUE}컨테이너 상태 확인 중...${NC}"
sleep 3

if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "${GREEN}✓ ${CONTAINER_NAME}가 성공적으로 시작되었습니다!${NC}"
    echo ""
    echo -e "${BLUE}컨테이너 정보:${NC}"
    docker ps --filter "name=${CONTAINER_NAME}" --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"

    # DB 준비 대기 (OS 인증 사용)
    echo ""
    # 초기 설치(볼륨이 비어있는 경우)는 10~15분 소요 → 대기 시간을 자동으로 연장
    # 기준: control.dbf 존재 여부로 초기/재기동 구분
    IS_FRESH=$(docker exec -u root ${CONTAINER_NAME} bash -l -c '[ -f /u01/app/oracle/oradata/XE/control.dbf ] && echo EXIST || echo FRESH' 2>/dev/null || echo FRESH)
    if [ "$IS_FRESH" = "FRESH" ]; then
        echo -e "${YELLOW}데이터베이스 OPEN 상태를 확인 중입니다... (초기 설치 감지: 최대 15분 대기)${NC}"
        MAX_WAIT=900  # 15분
    else
        echo -e "${YELLOW}데이터베이스 OPEN 상태를 확인 중입니다... (최대 3분)${NC}"
        MAX_WAIT=180  # 3분
    fi

    DB_OPENED=false
    START_TS=$(date +%s)
    while true; do
        if docker exec -u oracle ${CONTAINER_NAME} bash -l -c 'sqlplus -s / as sysdba <<'\''SQL'\''
SET PAGESIZE 0 FEEDBACK OFF VERIFY OFF HEADING OFF ECHO OFF
SELECT status FROM v$instance;
EXIT
SQL
' 2>/dev/null | tr -d "\r" | xargs | grep -qx "OPEN"; then
            echo -e "${GREEN}✓ 데이터베이스가 OPEN 상태입니다.${NC}"
            DB_OPENED=true
            break
        fi
        NOW_TS=$(date +%s)
        ELAPSED=$((NOW_TS - START_TS))
        if [ $ELAPSED -ge $MAX_WAIT ]; then
            break
        fi
        sleep 2
        # 10초마다 진행 상황 표시
        if [ $((ELAPSED % 10)) -lt 2 ]; then
            echo -e "${BLUE}대기 중... (${ELAPSED}s / ${MAX_WAIT}s)${NC}"
        fi
    done

    if [ "${DB_OPENED}" != "true" ]; then
        echo -e "${RED}✗ 데이터베이스가 OPEN 상태로 전환되지 않았습니다 (타임아웃)${NC}"
        echo -e "${BLUE}최근 로그:${NC}"
        docker logs --tail 200 ${CONTAINER_NAME}
        exit 1
    fi

    # 비밀번호 업데이트 (NEW_* 폐지, 개발용: SYS_PASSWORD/SYSTEM_PASSWORD만 사용)
    echo -e "${BLUE}SYS/SYSTEM 비밀번호를 적용합니다...${NC}"

    SYS_NEW="${SYS_PASSWORD}"
    SYSTEM_NEW="${SYSTEM_PASSWORD}"

    # 1차 시도: 기본 정책으로 변경
    if docker exec -u oracle -e SYS_NEW="${SYS_NEW}" -e SYSTEM_NEW="${SYSTEM_NEW}" ${CONTAINER_NAME} bash -l -c '
        sqlplus -s / as sysdba <<SQL
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER USER SYS IDENTIFIED BY "$SYS_NEW";
ALTER USER SYSTEM IDENTIFIED BY "$SYSTEM_NEW";
EXIT
SQL
    ' >/dev/null 2>&1; then
        echo -e "${GREEN}✓ 비밀번호 업데이트 완료${NC}"
    else
        echo -e "${YELLOW}⚠ 비밀번호 정책으로 인해 변경 실패, 검증 함수 비활성화 후 재시도합니다...${NC}"
        # 2차 시도: 비밀번호 검증 함수 비활성화 후 재시도 (개발 환경용)
        if docker exec -u oracle -e SYS_NEW="${SYS_NEW}" -e SYSTEM_NEW="${SYSTEM_NEW}" ${CONTAINER_NAME} bash -l -c '
            sqlplus -s / as sysdba <<SQL
WHENEVER SQLERROR EXIT SQL.SQLCODE
ALTER PROFILE DEFAULT LIMIT PASSWORD_VERIFY_FUNCTION NULL;
ALTER USER SYS IDENTIFIED BY "$SYS_NEW";
ALTER USER SYSTEM IDENTIFIED BY "$SYSTEM_NEW";
EXIT
SQL
        ' >/dev/null 2>&1; then
            echo -e "${GREEN}✓ 비밀번호 업데이트 완료 (검증 함수 비활성화 적용)${NC}"
        else
            echo -e "${RED}✗ 비밀번호 업데이트 실패${NC}"
        fi
    fi

    # 변경 검증: 비밀번호로 실제 로그인 테스트 (출력은 숨김)
    docker exec -u oracle -e SYSTEM_NEW="${SYSTEM_NEW}" ${CONTAINER_NAME} bash -l -c '
        echo "SELECT 1 FROM dual;" | sqlplus -L -s system/"$SYSTEM_NEW" > /dev/null
    ' && echo -e "${GREEN}✓ SYSTEM 계정 로그인 테스트 성공${NC}" || echo -e "${RED}✗ SYSTEM 계정 로그인 테스트 실패${NC}"
    docker exec -u oracle -e SYS_NEW="${SYS_NEW}" ${CONTAINER_NAME} bash -l -c '
        echo "SELECT 1 FROM dual;" | sqlplus -L -s sys/"$SYS_NEW" as sysdba > /dev/null
    ' && echo -e "${GREEN}✓ SYS 계정 로그인 테스트 성공${NC}" || echo -e "${RED}✗ SYS 계정 로그인 테스트 실패${NC}"

    echo ""
    # 호스트 포트 확인 (docker inspect 우선)
    HOST_PORT=$(docker inspect --format '{{ (index (index .NetworkSettings.Ports "1521/tcp") 0).HostPort }}' "${CONTAINER_NAME}" 2>/dev/null)
    if [ -z "$HOST_PORT" ]; then HOST_PORT="${PORT}"; fi
    echo -e "${GREEN}Oracle Database 접속 정보:${NC}"
    echo "  호스트: localhost"
    echo "  포트: ${HOST_PORT}"
    echo "  SID: XE"
    # 개발용: 비밀번호 평문 출력 (요청에 따라 기본 마스킹 제거)
    echo "  SYS 비밀번호: ${SYS_PASSWORD}"
    echo "  SYSTEM 비밀번호: ${SYSTEM_PASSWORD}"
    echo ""
    echo -e "${YELLOW}진행 상태는 다음 명령어로 확인할 수 있습니다:${NC}"
    echo "  docker logs -f ${CONTAINER_NAME}"
else
    echo -e "${RED}✗ 컨테이너 시작 실패${NC}"
    echo "로그 확인: docker logs ${CONTAINER_NAME}"
    exit 1
fi
