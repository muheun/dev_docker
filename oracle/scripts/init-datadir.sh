#!/bin/bash

# Oracle 데이터 디렉토리 초기화 스크립트
# 볼륨 매핑 시 기존 Oracle 데이터를 보존하기 위한 스크립트

ORACLE_BASE="/u01/app/oracle"
ORADATA_DIR="${ORACLE_BASE}/oradata"
XE_DATA_DIR="${ORADATA_DIR}/XE"
INIT_FLAG="${ORADATA_DIR}/.initialized"

echo "=== Oracle 데이터 디렉토리 초기화 시작 ==="

# 첫 실행 감지 (볼륨이 비어있는 경우)
if [ ! -f "${INIT_FLAG}" ]; then
    echo "첫 실행 감지 - Oracle 데이터 초기화 필요"
    
    # 임시 디렉토리에 기존 데이터 백업
    if [ -d "${XE_DATA_DIR}" ]; then
        echo "기존 Oracle 데이터를 임시 위치로 백업 중..."
        TEMP_BACKUP="/tmp/oracle_data_backup"
        rm -rf ${TEMP_BACKUP} 2>/dev/null
        mkdir -p ${TEMP_BACKUP}
        cp -R ${ORADATA_DIR}/* ${TEMP_BACKUP}/ 2>/dev/null || true
    fi
    
    # Oracle 시작 (데이터베이스 초기화)
    echo "Oracle 데이터베이스 시작 중..."
    /usr/sbin/startup.sh
    
    # Oracle이 완전히 시작될 때까지 대기
    echo "Oracle 초기화 대기 중..."
    for i in {1..30}; do
        if su - oracle -c "sqlplus -s / as sysdba <<< 'SELECT 1 FROM DUAL;'" 2>/dev/null | grep -q "1"; then
            echo "Oracle 초기화 완료!"
            break
        fi
        echo -n "."
        sleep 2
    done
    echo ""
    
    # 볼륨이 비어있었다면 데이터를 볼륨으로 복사
    if [ ! -d "${XE_DATA_DIR}" ] || [ -z "$(ls -A ${XE_DATA_DIR} 2>/dev/null)" ]; then
        echo "볼륨에 Oracle 데이터 복사 중..."
        
        # 임시 백업이 있다면 복원
        if [ -d "${TEMP_BACKUP}/XE" ]; then
            echo "백업된 데이터 복원 중..."
            cp -R ${TEMP_BACKUP}/* ${ORADATA_DIR}/ 2>/dev/null || true
            rm -rf ${TEMP_BACKUP}
        fi
        
        # 초기화 플래그 생성
        echo "$(date '+%Y-%m-%d %H:%M:%S')" > ${INIT_FLAG}
        echo "초기화 완료: ${INIT_FLAG}"
    fi
    
else
    echo "기존 데이터 감지 - Oracle 정상 시작"
    
    # Oracle 정상 시작
    /usr/sbin/startup.sh
    
    # Oracle이 시작될 때까지 대기
    echo "Oracle 시작 대기 중..."
    for i in {1..30}; do
        if su - oracle -c "sqlplus -s / as sysdba <<< 'SELECT 1 FROM DUAL;'" 2>/dev/null | grep -q "1"; then
            echo "Oracle 시작 완료!"
            break
        fi
        echo -n "."
        sleep 2
    done
    echo ""
fi

# 권한 설정
echo "권한 설정 중..."
chown -R oracle:dba ${ORACLE_BASE}
chmod -R 755 ${ORACLE_BASE}

echo "=== Oracle 데이터 디렉토리 초기화 완료 ==="

# 컨테이너 유지
tail -f /dev/null