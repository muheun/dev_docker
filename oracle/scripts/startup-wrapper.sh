#!/bin/bash

# Oracle 데이터 디렉토리 초기화 및 시작 스크립트
# 볼륨 매핑 시 기존 Oracle 데이터를 보존하면서 시작

ORACLE_BASE="/u01/app/oracle"
ORADATA_DIR="${ORACLE_BASE}/oradata"
XE_DATA_DIR="${ORADATA_DIR}/XE"
INIT_FLAG="${ORADATA_DIR}/.initialized"
BACKUP_DIR="/u01/app/oracle/oradata_backup"

echo "=== Oracle 시작 프로세스 시작 ==="

# 첫 실행 감지 (볼륨이 비어있는 경우)
if [ ! -f "${INIT_FLAG}" ]; then
    echo "첫 실행 감지 - 데이터 초기화 필요"
    
    # 볼륨이 비어있다면 백업 데이터 복원
    if [ ! -d "${XE_DATA_DIR}" ] || [ -z "$(ls -A ${XE_DATA_DIR} 2>/dev/null)" ]; then
        echo "빈 볼륨 감지 - 백업 데이터 복원 중..."
        
        if [ -d "${BACKUP_DIR}/XE" ]; then
            # 백업 데이터 복원
            echo "백업에서 Oracle 데이터 복원 중..."
            cp -R ${BACKUP_DIR}/* ${ORADATA_DIR}/
            echo "Oracle 데이터 복원 완료"
            
            # 파일 목록 확인
            echo "복원된 XE 디렉토리 내용:"
            ls -la ${XE_DATA_DIR}/ | head -10
        else
            echo "경고: 백업 데이터를 찾을 수 없습니다!"
            echo "백업 디렉토리 내용:"
            ls -la ${BACKUP_DIR}/
        fi
        
        # 초기화 플래그 생성
        echo "$(date '+%Y-%m-%d %H:%M:%S')" > ${INIT_FLAG}
        echo "초기화 완료 플래그 생성: ${INIT_FLAG}"
    fi
    
    # Oracle 시작
    echo "Oracle 데이터베이스 시작 중..."
    /usr/sbin/startup.sh
    
else
    echo "기존 데이터 감지 - Oracle 정상 시작"
    
    # Oracle 정상 시작
    /usr/sbin/startup.sh
fi

# Oracle이 완전히 시작될 때까지 대기
echo "Oracle 시작 확인 중..."
MAX_RETRIES=60
RETRY_COUNT=0

while [ ${RETRY_COUNT} -lt ${MAX_RETRIES} ]; do
    if su - oracle -c "sqlplus -s / as sysdba <<< 'SELECT 1 FROM DUAL;'" 2>/dev/null | grep -q "1"; then
        echo "Oracle 시작 완료!"
        break
    fi
    
    RETRY_COUNT=$((RETRY_COUNT + 1))
    if [ $((RETRY_COUNT % 10)) -eq 0 ]; then
        echo "대기 중... (${RETRY_COUNT}/${MAX_RETRIES})"
    fi
    sleep 2
done

if [ ${RETRY_COUNT} -eq ${MAX_RETRIES} ]; then
    echo "경고: Oracle 시작 확인 시간 초과"
fi

# 권한 설정
echo "권한 설정 중..."
chown -R oracle:dba ${ORACLE_BASE}
chmod -R 755 ${ORACLE_BASE}

echo "=== Oracle 시작 프로세스 완료 ==="

# 컨테이너 유지
tail -f /dev/null