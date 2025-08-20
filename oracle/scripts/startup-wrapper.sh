#!/bin/bash

# Oracle 단순 시작 스크립트
# Named Volume을 사용하므로 백업/복원 로직 불필요

echo "=== Oracle 시작 프로세스 시작 ==="

# Oracle 시작
echo "Oracle 데이터베이스 시작 중..."
/usr/sbin/startup.sh

# Oracle이 완전히 시작될 때까지 대기
echo "Oracle 시작 확인 중..."
MAX_RETRIES=60
RETRY_COUNT=0

while [ ${RETRY_COUNT} -lt ${MAX_RETRIES} ]; do
    # OPEN 상태를 명시적으로 확인
    STATUS=$(su - oracle -c "sqlplus -s / as sysdba <<< 'SELECT STATUS FROM V\$INSTANCE;'" 2>/dev/null | grep -E "OPEN|MOUNTED|STARTED")
    if [[ "$STATUS" == *"OPEN"* ]]; then
        echo "Oracle 완전 시작 완료! (STATUS: OPEN)"
        break
    elif [[ "$STATUS" == *"MOUNTED"* ]]; then
        echo "데이터베이스 마운트됨, OPEN 시도 중..."
        su - oracle -c "sqlplus / as sysdba <<< 'ALTER DATABASE OPEN;'" 2>/dev/null
    fi
    
    RETRY_COUNT=$((RETRY_COUNT + 1))
    if [ $((RETRY_COUNT % 10)) -eq 0 ]; then
        echo "대기 중... (${RETRY_COUNT}/${MAX_RETRIES}) 현재 상태: $STATUS"
    fi
    sleep 2
done

if [ ${RETRY_COUNT} -eq ${MAX_RETRIES} ]; then
    echo "경고: Oracle 시작 확인 시간 초과"
fi

echo "=== Oracle 시작 프로세스 완료 ==="

# 컨테이너 유지
tail -f /dev/null