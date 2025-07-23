#!/bin/bash
# Tibero data import helper script

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default values
TB_USER="${TB_USER:-tibero}"
TB_PASS="${TB_PASS:-tibero123!}"
TB_SID="${TB_SID:-TIBERO}"
DUMP_DIR="/opt/tibero/dump"
LOG_DIR="/opt/tibero/instance/${TB_SID}/log"

# Check arguments
if [ $# -lt 1 ]; then
    echo -e "${RED}Usage: $0 <dump_file> [mode] [options]${NC}"
    echo "Modes:"
    echo "  full    - Import entire database (default)"
    echo "  user    - Import specific user (set USER=username)"
    echo "  table   - Import specific tables (set TABLES=table1,table2)"
    echo "  remap   - Import with user remapping (set FROMUSER=old TOUSER=new)"
    echo ""
    echo "Examples:"
    echo "  $0 data.dat"
    echo "  $0 data.dat full"
    echo "  USER=APP_USER $0 data.dat user"
    echo "  TABLES=EMP,DEPT $0 data.dat table"
    echo "  FROMUSER=PROD TOUSER=DEV $0 data.dat remap"
    exit 1
fi

DUMP_FILE=$1
IMPORT_MODE=${2:-full}

# Check if dump file exists
if [ ! -f "${DUMP_DIR}/${DUMP_FILE}" ]; then
    echo -e "${RED}Error: Dump file '${DUMP_FILE}' not found in ${DUMP_DIR}${NC}"
    echo "Available dump files:"
    ls -la ${DUMP_DIR}/*.dat 2>/dev/null || echo "No .dat files found"
    exit 1
fi

echo -e "${GREEN}Starting Tibero import...${NC}"
echo "Mode: ${IMPORT_MODE}"
echo "File: ${DUMP_FILE}"
echo "User: ${TB_USER}"
echo "SID: ${TB_SID}"
echo ""

# Build base command
BASE_CMD="tbimport username=${TB_USER} password=${TB_PASS} sid=${TB_SID} file=${DUMP_DIR}/${DUMP_FILE}"

# Add log file
LOG_FILE="${LOG_DIR}/import_$(date +%Y%m%d_%H%M%S).log"
BASE_CMD="${BASE_CMD} log=${LOG_FILE}"

# Execute based on mode
case ${IMPORT_MODE} in
    full)
        echo -e "${YELLOW}Performing full database import...${NC}"
        CMD="${BASE_CMD} full=y ignore=y"
        ;;
    
    user)
        if [ -z "${USER}" ]; then
            echo -e "${RED}Error: USER environment variable not set${NC}"
            echo "Usage: USER=username $0 ${DUMP_FILE} user"
            exit 1
        fi
        echo -e "${YELLOW}Importing user: ${USER}${NC}"
        CMD="${BASE_CMD} user=${USER} ignore=y"
        ;;
    
    table)
        if [ -z "${TABLES}" ]; then
            echo -e "${RED}Error: TABLES environment variable not set${NC}"
            echo "Usage: TABLES=table1,table2 $0 ${DUMP_FILE} table"
            exit 1
        fi
        echo -e "${YELLOW}Importing tables: ${TABLES}${NC}"
        CMD="${BASE_CMD} table=${TABLES} ignore=y"
        ;;
    
    remap)
        if [ -z "${FROMUSER}" ] || [ -z "${TOUSER}" ]; then
            echo -e "${RED}Error: FROMUSER and TOUSER must be set${NC}"
            echo "Usage: FROMUSER=old TOUSER=new $0 ${DUMP_FILE} remap"
            exit 1
        fi
        echo -e "${YELLOW}Remapping from ${FROMUSER} to ${TOUSER}${NC}"
        CMD="${BASE_CMD} fromuser=${FROMUSER} touser=${TOUSER} ignore=y"
        ;;
    
    *)
        echo -e "${RED}Error: Unknown mode '${IMPORT_MODE}'${NC}"
        exit 1
        ;;
esac

# Add optional parameters
[ -n "${CHARSET}" ] && CMD="${CMD} charset=${CHARSET}"
[ -n "${REMAP_TABLESPACE}" ] && CMD="${CMD} remap_tablespace=${REMAP_TABLESPACE}"

echo "Executing: ${CMD}"
echo ""

# Execute import
${CMD}
RESULT=$?

if [ ${RESULT} -eq 0 ]; then
    echo -e "${GREEN}Import completed successfully!${NC}"
    echo "Log file: ${LOG_FILE}"
else
    echo -e "${RED}Import failed with error code: ${RESULT}${NC}"
    echo "Check log file: ${LOG_FILE}"
    # Show last 20 lines of log
    echo ""
    echo "Last 20 lines of log:"
    tail -20 ${LOG_FILE} 2>/dev/null
fi

exit ${RESULT}