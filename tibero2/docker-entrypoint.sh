#!/bin/bash
set -e

# 환경 변수 설정
export TB_HOME="/opt/tibero"
export TB_BASE="/opt/tibero"
export TB_SID="${TB_SID:-devdb}"
export TB_PROF_DIR="${TB_HOME}/bin/prof"
export LD_LIBRARY_PATH="${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}"
export PATH="${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}"
export JAVA_HOME="/usr/lib/jvm/java-11-openjdk"

echo "=================================================="
echo " Tibero 데이터베이스 컨테이너"
echo "=================================================="
echo "TB_SID: ${TB_SID}"
echo ""

# 데이터베이스 존재 여부 확인 (데이터 디렉토리로 판단)
if [ -d "${TB_HOME}/database/${TB_SID}" ]; then
    echo "데이터베이스 디렉토리를 찾았습니다."
    
    # tip 파일 확인 및 재생성
    if [ ! -f "${TB_HOME}/config/${TB_SID}.tip" ]; then
        echo "tip 파일이 없습니다. 재생성 중..."
        cd ${TB_HOME}/config && ./gen_tip.sh > /dev/null 2>&1
        echo "tip 파일이 재생성되었습니다."
    fi
    
    # 이미 실행 중인지 확인
    if pgrep -f "tbsvr" > /dev/null; then
        echo "Tibero가 이미 실행 중입니다."
    else
        echo "Tibero를 시작합니다..."
        # 이전 프로세스 정리 (오류 메시지 억제)
        tbdown immediate >/dev/null 2>&1 || true
        sleep 2
        
        # 데이터베이스 시작
        tbboot
        echo "Tibero가 시작되었습니다."
    fi
else
    echo "데이터베이스가 초기화되지 않았습니다."
    echo "다음 명령어를 실행하여 초기화하세요:"
    echo "  ./scripts/tibero/1.init.sh"
fi

echo ""
echo "컨테이너가 준비되었습니다."
echo ""

# 정상 종료를 위한 시그널 트랩
cleanup() {
    echo "종료 신호를 받았습니다..."
    if pgrep -f "tbsvr" > /dev/null; then
        echo "Tibero를 정상적으로 종료합니다..."
        tbdown immediate
        sleep 2
    fi
    exit 0
}

trap cleanup SIGTERM SIGINT

# 컨테이너 실행 유지
tail -f /dev/null &
wait $!