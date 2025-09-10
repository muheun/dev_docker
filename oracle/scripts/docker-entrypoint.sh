#!/bin/bash

# Oracle 컨테이너 엔트리포인트
# - DB 시작(/usr/sbin/startup.sh)
# - 상태 1회 출력(OPEN/MOUNTED/STARTED)
# - 컨테이너 keep-alive (tail -f /dev/null)

echo "=== Oracle 시작 프로세스 시작 ==="

echo "Oracle 데이터베이스 시작 중..."
/usr/sbin/startup.sh

# 리스너 설정 수정 (외부 접속 허용)
echo "리스너 설정 수정 중..."
if [ -f /u01/app/oracle/product/11.2.0/xe/network/admin/listener.ora ]; then
    # 기존 listener.ora 백업
    cp /u01/app/oracle/product/11.2.0/xe/network/admin/listener.ora /u01/app/oracle/product/11.2.0/xe/network/admin/listener.ora.original
    
    # 0.0.0.0으로 바인딩하도록 수정
    cat > /u01/app/oracle/product/11.2.0/xe/network/admin/listener.ora << 'EOF'
# listener.ora Network Configuration File:

SID_LIST_LISTENER =
  (SID_LIST =
    (SID_DESC =
      (SID_NAME = PLSExtProc)
      (ORACLE_HOME = /u01/app/oracle/product/11.2.0/xe)
      (PROGRAM = extproc)
    )
    (SID_DESC =
      (SID_NAME = XE)
      (ORACLE_HOME = /u01/app/oracle/product/11.2.0/xe)
    )
  )

LISTENER =
  (DESCRIPTION_LIST =
    (DESCRIPTION =
      (ADDRESS = (PROTOCOL = IPC)(KEY = EXTPROC_FOR_XE))
      (ADDRESS = (PROTOCOL = TCP)(HOST = 0.0.0.0)(PORT = 1521))
    )
  )

DEFAULT_SERVICE_LISTENER = (XE)
EOF
    
    # 리스너 재시작
    echo "리스너 재시작 중..."
    su - oracle -c "lsnrctl stop" 2>/dev/null || true
    sleep 2
    su - oracle -c "lsnrctl start"
    echo "리스너 설정 완료"
fi

# 간단 상태 출력(참고용), 강제 OPEN 시도는 하지 않음
echo "Oracle 시작 확인 중..."
# SQLPlus 결과를 캡처하여 한국어 상태 메시지로 출력
STATUS=$(su - oracle -c 'sqlplus -s / as sysdba <<'\''SQL'\''
SET PAGESIZE 0 FEEDBACK OFF VERIFY OFF HEADING OFF ECHO OFF
SELECT STATUS FROM V$INSTANCE;
EXIT
SQL
' 2>/dev/null | tr -d '\r' | xargs)

case "$STATUS" in
  OPEN)
    echo "데이터베이스 상태: OPEN (오픈됨)"
    ;;
  MOUNTED)
    echo "데이터베이스 상태: MOUNTED (마운트됨)"
    echo "기존 볼륨 감지 - 데이터베이스를 OPEN 상태로 전환 중..."
    
    # 먼저 일반 OPEN 시도
    OPEN_RESULT=$(su - oracle -c 'sqlplus -s / as sysdba <<'\''SQL'\''
ALTER DATABASE OPEN;
EXIT
SQL
' 2>&1)
    
    if echo "$OPEN_RESULT" | grep -q "ORA-00314\|ORA-00312"; then
      echo "리두 로그 문제 감지 - 강제 복구 모드 시작..."
      
      # 리두 로그 클리어 및 강제 오픈 시도
      su - oracle -c 'sqlplus -s / as sysdba <<'\''SQL'\''
SHUTDOWN ABORT;
STARTUP MOUNT;
ALTER DATABASE CLEAR UNARCHIVED LOGFILE GROUP 1;
ALTER DATABASE CLEAR UNARCHIVED LOGFILE GROUP 2;
ALTER DATABASE OPEN RESETLOGS;
EXIT
SQL
' 2>&1 | grep -v "^$"
      
      # 그래도 실패하면 데이터 파일 복구 시도
      STATUS_CHECK=$(su - oracle -c 'sqlplus -s / as sysdba <<'\''SQL'\''
SET PAGESIZE 0 FEEDBACK OFF VERIFY OFF HEADING OFF ECHO OFF
SELECT STATUS FROM V$INSTANCE;
EXIT
SQL
' 2>/dev/null | tr -d '\r' | xargs)
      
      if [ "$STATUS_CHECK" != "OPEN" ]; then
        echo "일반 복구 실패. 불완전 복구 시도..."
        su - oracle -c 'sqlplus -s / as sysdba <<'\''SQL'\''
SHUTDOWN ABORT;
STARTUP MOUNT;
RECOVER DATABASE UNTIL CANCEL;
CANCEL
ALTER DATABASE OPEN RESETLOGS;
EXIT
SQL
' 2>&1 | grep -v "^$"
      fi
    fi
    
    # 최종 상태 확인
    STATUS=$(su - oracle -c 'sqlplus -s / as sysdba <<'\''SQL'\''
SET PAGESIZE 0 FEEDBACK OFF VERIFY OFF HEADING OFF ECHO OFF
SELECT STATUS FROM V$INSTANCE;
EXIT
SQL
' 2>/dev/null | tr -d '\r' | xargs)
    
    if [ "$STATUS" = "OPEN" ]; then
      echo "데이터베이스가 성공적으로 OPEN 되었습니다."
    else
      echo "데이터베이스 OPEN 실패. 현재 상태: $STATUS"
      echo "경고: 데이터베이스 복구에 실패했습니다. 볼륨 재생성이 필요할 수 있습니다."
    fi
    ;;
  STARTED)
    echo "데이터베이스 상태: STARTED (시작됨)"
    ;;
  *)
    echo "데이터베이스 상태 확인 실패 또는 알 수 없는 상태: $STATUS"
    ;;
 esac

echo "=== Oracle 시작 프로세스 완료 ==="

# 컨테이너 유지
tail -f /dev/null

