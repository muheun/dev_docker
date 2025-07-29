#!/bin/bash

echo "=================================================="
echo " Tibero 데이터베이스 초기화"
echo "=================================================="
echo ""

# 컨테이너 이름 설정
CONTAINER_NAME="${TIBERO1_CONTAINER_NAME:-dev-tibero1}"

# 컨테이너 실행 확인
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    echo "오류: ${CONTAINER_NAME} 컨테이너가 실행 중이지 않습니다!"
    echo "먼저 컨테이너를 시작하세요:"
    echo "  ./scripts/start-db.sh tibero"
    exit 1
fi

# 환경 변수 로드
if [ -f .env ]; then
    # TIBERO1_ 로 시작하는 변수만 로드
    export $(grep -E '^TIBERO1_' .env | xargs)
fi

echo "Tibero 데이터베이스를 초기화합니다..."
echo "  SID: ${TIBERO1_SID}"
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

# 컨테이너 내에서 초기화 실행
docker exec -it -u root \
    -e TIBERO_SID="${TIBERO1_SID}" \
    -e TIBERO_USER="${TIBERO1_USER}" \
    -e TIBERO_PASSWORD="${TIBERO1_PASSWORD}" \
    -e DB_CHARSET="${DB_CHARSET}" \
    ${CONTAINER_NAME} bash -c '
    # 환경 설정
    export TB_HOME="/opt/tibero"
    export TB_BASE="/opt/tibero"
    export TB_SID="${TIBERO_SID}"
    export TB_PROF_DIR="${TB_HOME}/bin/prof"
    export LD_LIBRARY_PATH="${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}"
    export PATH="${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}"
    export JAVA_HOME="/usr/lib/jvm/java-11-openjdk"
    
    # 마운트된 볼륨의 권한 수정
    echo "권한을 수정하는 중..."
    chown -R tibero:dba "${TB_BASE}/database" "${TB_BASE}/dump" "${TB_BASE}/init" 2>/dev/null || true
    
    # 나머지 작업을 위해 tibero 사용자로 전환
    su - tibero << TIBERO_INIT
    
    # tibero 사용자를 위한 환경 재설정
    export TB_HOME="/opt/tibero"
    export TB_BASE="/opt/tibero"
    export TB_SID="${TIBERO_SID}"
    export TB_PROF_DIR="${TB_HOME}/bin/prof"
    export LD_LIBRARY_PATH="${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}"
    export PATH="${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}"
    export JAVA_HOME="/usr/lib/jvm/java-11-openjdk"
    
    # 데이터베이스 초기화 여부 확인
    if [ -f "${TB_HOME}/config/${TB_SID}.tip" ]; then
        echo "데이터베이스가 이미 초기화되어 있습니다."
        echo "데이터베이스 생성을 건너뜁니다."
    else
        echo ""
        echo "새 데이터베이스를 생성합니다..."
        
        # tip 파일 생성
        echo "1. tip 파일 생성 중..."
        cd ${TB_HOME}/config && ./gen_tip.sh
        
        # 데이터베이스 생성
        echo ""
        echo "2. ${DB_CHARSET} 캐릭터셋으로 데이터베이스 생성 중 (몇 분 소요될 수 있습니다)..."
        cd ${TB_HOME}/bin && tbctl create_db -ch ${DB_CHARSET}
        
        echo ""
        echo "${DB_CHARSET} 캐릭터셋으로 데이터베이스가 성공적으로 생성되었습니다!"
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
    echo "  ./scripts/tibero/2.create-user.sh"
    echo ""
    echo "또는 사용자 정의 사용자명/비밀번호로:"
    echo "  ./scripts/tibero/2.create-user.sh myuser mypassword"
    
TIBERO_INIT
'

if [ $? -eq 0 ]; then
    echo ""
    echo "=================================================="
    echo " Tibero 초기화가 성공적으로 완료되었습니다!"
    echo "=================================================="
    echo ""
    echo "접속 정보:"
    echo "  호스트: localhost"
    echo "  포트: ${TIBERO1_PORT:-18629}"
    echo "  SID: ${TIBERO1_SID}"
    echo "  캐릭터셋: ${DB_CHARSET}"
    echo ""
    echo "사용자 생성:"
    echo "  ./scripts/tibero/2.create-user.sh"
    echo ""
    echo "기본 sys 접속:"
    echo "  docker exec -it ${CONTAINER_NAME} tbsql sys/tibero"
else
    echo ""
    echo "오류: Tibero 초기화 실패!"
    exit 1
fi