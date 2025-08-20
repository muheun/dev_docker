#!/bin/bash
# Tibero 모든 스키마 백업 스크립트

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# 백업 디렉토리
BACKUP_ROOT="/mnt/c/devs/workspace/dev_docker/tibero2/dump"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BACKUP_DIR="${BACKUP_ROOT}/full_backup_${TIMESTAMP}"
LOG_FILE="${BACKUP_DIR}/backup_summary.log"

# 백업 디렉토리 생성
mkdir -p "${BACKUP_DIR}"

# 로그 시작
echo "=== Tibero 전체 스키마 백업 ===" | tee "${LOG_FILE}"
echo "시작 시간: $(date)" | tee -a "${LOG_FILE}"
echo "" | tee -a "${LOG_FILE}"

# 테이블이 있는 스키마 목록 (LBACSYS 제외 - 시스템 스키마)
SCHEMAS=(
    "ARKO2017_BAK"
    "ARKO2020"
    "ARKOBANG2017_BAK"
    "ARKOBANG2020"
    "ARKO_DM"
    "ASQUARE"
    "CMS_ARKO"
    "CMS_ARKO_BAK"
    "ITCS"
    "OPENAPI"
)

# 백업 결과 저장 배열
declare -A BACKUP_STATUS
declare -A BACKUP_SIZE
declare -A BACKUP_TIME

# 각 스키마 백업
for SCHEMA in "${SCHEMAS[@]}"; do
    echo -e "${BLUE}백업 시작: ${SCHEMA}${NC}" | tee -a "${LOG_FILE}"
    START_TIME=$(date +%s)
    
    # tbexport 실행
    docker exec -u root dev-tibero2 su - tibero -c "
        tbexport username=${SCHEMA} password=1234 sid=devdb \
        file=/opt/tibero/dump/full_backup_${TIMESTAMP}/${SCHEMA}_backup.dat \
        log=/opt/tibero/dump/full_backup_${TIMESTAMP}/${SCHEMA}_backup.log \
        USER=${SCHEMA}
    " 2>&1 | tee -a "${LOG_FILE}"
    
    # 백업 결과 확인
    if [ -f "${BACKUP_DIR}/${SCHEMA}_backup.dat" ]; then
        END_TIME=$(date +%s)
        ELAPSED=$((END_TIME - START_TIME))
        
        # 파일 크기 확인
        FILE_SIZE=$(du -h "${BACKUP_DIR}/${SCHEMA}_backup.dat" 2>/dev/null | cut -f1)
        
        BACKUP_STATUS[$SCHEMA]="SUCCESS"
        BACKUP_SIZE[$SCHEMA]=$FILE_SIZE
        BACKUP_TIME[$SCHEMA]=$ELAPSED
        
        echo -e "${GREEN}✓ ${SCHEMA} 백업 완료 (${FILE_SIZE}, ${ELAPSED}초)${NC}" | tee -a "${LOG_FILE}"
    else
        BACKUP_STATUS[$SCHEMA]="FAILED"
        BACKUP_SIZE[$SCHEMA]="N/A"
        BACKUP_TIME[$SCHEMA]="N/A"
        
        echo -e "${RED}✗ ${SCHEMA} 백업 실패${NC}" | tee -a "${LOG_FILE}"
    fi
    echo "" | tee -a "${LOG_FILE}"
done

# 백업 요약
echo "=== 백업 요약 ===" | tee -a "${LOG_FILE}"
echo "완료 시간: $(date)" | tee -a "${LOG_FILE}"
echo "" | tee -a "${LOG_FILE}"

SUCCESS_COUNT=0
FAIL_COUNT=0

for SCHEMA in "${SCHEMAS[@]}"; do
    if [ "${BACKUP_STATUS[$SCHEMA]}" = "SUCCESS" ]; then
        ((SUCCESS_COUNT++))
        echo "✓ ${SCHEMA}: ${BACKUP_SIZE[$SCHEMA]} (${BACKUP_TIME[$SCHEMA]}초)" | tee -a "${LOG_FILE}"
    else
        ((FAIL_COUNT++))
        echo "✗ ${SCHEMA}: 실패" | tee -a "${LOG_FILE}"
    fi
done

echo "" | tee -a "${LOG_FILE}"
echo "성공: ${SUCCESS_COUNT}개" | tee -a "${LOG_FILE}"
echo "실패: ${FAIL_COUNT}개" | tee -a "${LOG_FILE}"
echo "백업 위치: ${BACKUP_DIR}" | tee -a "${LOG_FILE}"

# JSON 형식의 백업 정보 파일 생성
cat > "${BACKUP_DIR}/backup_info.json" << EOF
{
  "backup_date": "$(date -Iseconds)",
  "backup_type": "multi_schema",
  "schemas_count": ${#SCHEMAS[@]},
  "success_count": ${SUCCESS_COUNT},
  "fail_count": ${FAIL_COUNT},
  "schemas": [
EOF

FIRST=true
for SCHEMA in "${SCHEMAS[@]}"; do
    if [ "$FIRST" = true ]; then
        FIRST=false
    else
        echo "," >> "${BACKUP_DIR}/backup_info.json"
    fi
    
    cat >> "${BACKUP_DIR}/backup_info.json" << EOF
    {
      "name": "${SCHEMA}",
      "status": "${BACKUP_STATUS[$SCHEMA]}",
      "size": "${BACKUP_SIZE[$SCHEMA]}",
      "time_seconds": "${BACKUP_TIME[$SCHEMA]}"
    }
EOF
done

cat >> "${BACKUP_DIR}/backup_info.json" << EOF

  ]
}
EOF

echo ""
echo -e "${GREEN}백업 작업이 완료되었습니다!${NC}"