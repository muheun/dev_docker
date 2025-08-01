#!/bin/bash

echo -e "\033[0;34m=================================================="
echo " Tibero 데이터베이스 초기화"
echo "=================================================="
echo -e "\033[0m"

# 스크립트 디렉토리 확인
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo -e "\033[0;31m오류: .env 파일을 찾을 수 없습니다.\033[0m"
    exit 1
fi

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo -e "\033[0;31m오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!\033[0m"
    echo "먼저 컨테이너를 시작하세요:"
    echo "  ./scripts/start.sh"
    exit 1
fi

echo "Tibero 데이터베이스를 초기화합니다..."
echo "  SID: ${SID}"
echo ""

# 캐릭터셋 선택
echo "데이터베이스 캐릭터셋을 선택하세요:"
echo "  1) UTF8 (기본)"
echo "  2) MSWIN949 (MS949)"
echo "  3) KO16KSC5601 (EUC-KR)"
read -p "선택 (1-3, 기본: 1): " CHARSET_CHOICE

case "$CHARSET_CHOICE" in
    2) 
        DB_CHARSET="MSWIN949"
        echo "MSWIN949 캐릭터셋을 사용합니다."
        ;;
    3) 
        DB_CHARSET="KO16KSC5601"
        echo "KO16KSC5601 (EUC-KR) 캐릭터셋을 사용합니다."
        ;;
    *) 
        DB_CHARSET="UTF8"
        echo "UTF8 캐릭터셋을 사용합니다."
        ;;
esac
echo ""

# 초기화 스크립트 생성
INIT_SCRIPT=$(mktemp)
cat > "$INIT_SCRIPT" << 'EOF'
#!/bin/bash
set -e

# 환경 변수 설정
echo "환경 변수 설정 중..."
export TB_HOME="/opt/tibero"
export TB_BASE="/opt/tibero"
export TB_SID="__TIBERO_SID__"
export TB_PROF_DIR="${TB_HOME}/bin/prof"
export LD_LIBRARY_PATH="${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}"
export PATH="${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}"
export JAVA_HOME="/usr/lib/jvm/java-11-openjdk"
export DB_CHARSET="__DB_CHARSET__"

echo "환경 변수 설정 완료 - TB_SID: ${TB_SID}"

# 마운트된 볼륨의 권한 수정 (root로 실행)
if [ "$(id -u)" = "0" ]; then
    echo "권한을 수정하는 중..."
    chown -R tibero:dba "${TB_BASE}/database" "${TB_BASE}/dump" "${TB_BASE}/init" 2>/dev/null || true
    echo "권한 수정 완료"
    
    # tibero 사용자로 스크립트 재실행
    echo "tibero 사용자로 전환하여 초기화를 진행합니다..."
    exec su tibero -c "$0"
fi

# 데이터베이스 초기화 여부 확인
echo ""
echo "데이터베이스 초기화 여부 확인 중..."
if [ -f "${TB_HOME}/config/${TB_SID}.tip" ]; then
    echo "데이터베이스가 이미 초기화되어 있습니다. (tip 파일 존재: ${TB_HOME}/config/${TB_SID}.tip)"
    echo "데이터베이스 생성을 건너뜁니다."
else
    echo ""
    echo "새 데이터베이스를 생성합니다..."
    
    # tip 파일 생성
    echo "1. tip 파일 생성 중..."
    cd ${TB_HOME}/config
    echo "현재 디렉토리: $(pwd)"
    ./gen_tip.sh
    if [ $? -eq 0 ]; then
        echo "tip 파일 생성 성공"
    else
        echo "오류: tip 파일 생성 실패!"
        exit 1
    fi
    
    # 데이터베이스 생성
    echo ""
    echo "2. ${DB_CHARSET} 캐릭터셋으로 데이터베이스 생성 중 (몇 분 소요될 수 있습니다)..."
    cd ${TB_HOME}/bin
    echo "현재 디렉토리: $(pwd)"
    tbctl create_db -ch ${DB_CHARSET}
    if [ $? -eq 0 ]; then
        echo ""
        echo "${DB_CHARSET} 캐릭터셋으로 데이터베이스가 성공적으로 생성되었습니다!"
    else
        echo "오류: 데이터베이스 생성 실패!"
        exit 1
    fi
fi

# 데이터베이스 실행 확인
echo ""
echo "데이터베이스 실행 여부를 확인합니다..."
if ! pgrep -f "tbsvr" > /dev/null; then
    echo "데이터베이스가 실행 중이지 않습니다. Tibero를 시작합니다..."
    tbboot
    
    # 데이터베이스 준비 대기
    echo "데이터베이스가 준비될 때까지 기다리는 중..."
    for i in {1..30}; do
        if tbsql sys/tibero -c "SELECT 1 FROM DUAL" > /dev/null 2>&1; then
            echo "데이터베이스가 준비되었습니다!"
            break
        fi
        echo -n "."
        sleep 2
    done
    echo ""
else
    echo "데이터베이스가 이미 실행 중입니다."
fi

echo ""
echo "데이터베이스 초기화가 완료되었습니다!"
echo ""
echo "사용자를 생성하려면 다음 명령어를 실행하세요:"
echo "  ./scripts/2.create-user.sh"
echo ""
echo "또는 사용자 정의 사용자명/비밀번호로:"
echo "  ./scripts/2.create-user.sh myuser mypassword"
EOF

# 변수 치환
sed -i "s/__TIBERO_SID__/${SID}/g" "$INIT_SCRIPT"
sed -i "s/__DB_CHARSET__/${DB_CHARSET}/g" "$INIT_SCRIPT"

# 스크립트 실행 권한 부여
chmod +x "$INIT_SCRIPT"

# 컨테이너 내에서 초기화 실행
echo "컨테이너 내부에서 초기화를 시작합니다..."
docker exec -i -u root ${CONTAINER_NAME} bash -c "cat > /tmp/init_tibero.sh && chmod +x /tmp/init_tibero.sh && /tmp/init_tibero.sh && rm -f /tmp/init_tibero.sh" < "$INIT_SCRIPT"

# Docker exec 명령어의 종료 코드 확인
EXIT_CODE=$?
echo ""
echo "Docker exec 종료 코드: $EXIT_CODE"

# 임시 스크립트 삭제
rm -f "$INIT_SCRIPT"

if [ $EXIT_CODE -eq 0 ]; then
    echo ""
    echo -e "\033[0;32m=================================================="
    echo " Tibero 초기화가 성공적으로 완료되었습니다!"
    echo "=================================================="
    echo -e "\033[0m"
    echo "접속 정보:"
    echo "  호스트: localhost"
    echo "  포트: ${PORT:-18629}"
    echo "  SID: ${SID}"
    echo "  캐릭터셋: ${DB_CHARSET}"
    echo ""
    echo "사용자 생성:"
    echo "  ./scripts/2.create-user.sh"
    echo ""
    echo "기본 sys 접속:"
    echo "  docker exec -it ${CONTAINER_NAME} tbsql sys/tibero"
else
    echo ""
    echo -e "\033[0;31m오류: Tibero 초기화 실패!\033[0m"
    exit 1
fi