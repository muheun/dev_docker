#!/bin/bash
# Tibero 데이터 임포트 헬퍼 스크립트

# 출력용 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # 색상 없음

# 기본값 설정
TB_USER="${TB_USER:-tibero}"
TB_PASS="${TB_PASS:-tibero123!}"
TB_SID="${TB_SID:-TIBERO}"
DUMP_DIR="/opt/tibero/dump"
LOG_DIR="/opt/tibero/instance/${TB_SID}/log"

# 인자 확인
if [ $# -lt 1 ]; then
    echo -e "${RED}사용법: $0 <dump_file> [mode] [options]${NC}"
    echo "모드:"
    echo "  full    - 전체 데이터베이스 임포트 (기본값)"
    echo "  user    - 특정 사용자 임포트 (USER=username 설정)"
    echo "  table   - 특정 테이블 임포트 (TABLES=table1,table2 설정)"
    echo "  remap   - 사용자 재매핑 임포트 (FROMUSER=old TOUSER=new 설정)"
    echo ""
    echo "예제:"
    echo "  $0 data.dat"
    echo "  $0 data.dat full"
    echo "  USER=APP_USER $0 data.dat user"
    echo "  TABLES=EMP,DEPT $0 data.dat table"
    echo "  FROMUSER=PROD TOUSER=DEV $0 data.dat remap"
    exit 1
fi

DUMP_FILE=$1
IMPORT_MODE=${2:-full}

# 덤프 파일 존재 확인
if [ ! -f "${DUMP_DIR}/${DUMP_FILE}" ]; then
    echo -e "${RED}오류: 덤프 파일 '${DUMP_FILE}'을(를) ${DUMP_DIR}에서 찾을 수 없습니다${NC}"
    echo "사용 가능한 덤프 파일:"
    ls -la ${DUMP_DIR}/*.dat 2>/dev/null || echo ".dat 파일이 없습니다"
    exit 1
fi

echo -e "${GREEN}Tibero 임포트를 시작합니다...${NC}"
echo "모드: ${IMPORT_MODE}"
echo "파일: ${DUMP_FILE}"
echo "사용자: ${TB_USER}"
echo "SID: ${TB_SID}"
echo ""

# 기본 명령어 구성
BASE_CMD="tbimport username=${TB_USER} password=${TB_PASS} sid=${TB_SID} file=${DUMP_DIR}/${DUMP_FILE}"

# 로그 파일 추가
LOG_FILE="${LOG_DIR}/import_$(date +%Y%m%d_%H%M%S).log"
BASE_CMD="${BASE_CMD} log=${LOG_FILE}"

# 모드에 따라 실행
case ${IMPORT_MODE} in
    full)
        echo -e "${YELLOW}전체 데이터베이스 임포트를 수행합니다...${NC}"
        CMD="${BASE_CMD} full=y ignore=y"
        ;;
    
    user)
        if [ -z "${USER}" ]; then
            echo -e "${RED}오류: USER 환경 변수가 설정되지 않았습니다${NC}"
            echo "사용법: USER=username $0 ${DUMP_FILE} user"
            exit 1
        fi
        echo -e "${YELLOW}사용자 임포트: ${USER}${NC}"
        CMD="${BASE_CMD} user=${USER} ignore=y"
        ;;
    
    table)
        if [ -z "${TABLES}" ]; then
            echo -e "${RED}오류: TABLES 환경 변수가 설정되지 않았습니다${NC}"
            echo "사용법: TABLES=table1,table2 $0 ${DUMP_FILE} table"
            exit 1
        fi
        echo -e "${YELLOW}테이블 임포트: ${TABLES}${NC}"
        CMD="${BASE_CMD} table=${TABLES} ignore=y"
        ;;
    
    remap)
        if [ -z "${FROMUSER}" ] || [ -z "${TOUSER}" ]; then
            echo -e "${RED}오류: FROMUSER와 TOUSER를 설정해야 합니다${NC}"
            echo "사용법: FROMUSER=old TOUSER=new $0 ${DUMP_FILE} remap"
            exit 1
        fi
        echo -e "${YELLOW}${FROMUSER}에서 ${TOUSER}로 재매핑${NC}"
        CMD="${BASE_CMD} fromuser=${FROMUSER} touser=${TOUSER} ignore=y"
        ;;
    
    *)
        echo -e "${RED}오류: 알 수 없는 모드 '${IMPORT_MODE}'${NC}"
        exit 1
        ;;
esac

# 선택적 매개변수 추가
[ -n "${CHARSET}" ] && CMD="${CMD} charset=${CHARSET}"
[ -n "${REMAP_TABLESPACE}" ] && CMD="${CMD} remap_tablespace=${REMAP_TABLESPACE}"

echo "실행 중: ${CMD}"
echo ""

# 임포트 실행
${CMD}
RESULT=$?

if [ ${RESULT} -eq 0 ]; then
    echo -e "${GREEN}임포트가 성공적으로 완료되었습니다!${NC}"
    echo "로그 파일: ${LOG_FILE}"
else
    echo -e "${RED}임포트 실패, 오류 코드: ${RESULT}${NC}"
    echo "로그 파일 확인: ${LOG_FILE}"
    # 로그의 마지막 20줄 표시
    echo ""
    echo "로그의 마지막 20줄:"
    tail -20 ${LOG_FILE} 2>/dev/null
fi

exit ${RESULT}