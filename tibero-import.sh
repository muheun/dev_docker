#!/bin/bash
# Tibero Data Import Helper Script for Host System
# This script helps you import data into Tibero container from host system

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Container name
CONTAINER="dev-tibero"

# Function to show usage
show_usage() {
    echo -e "${CYAN}=== Tibero Data Import Helper ===${NC}"
    echo ""
    echo -e "${GREEN}Usage:${NC} $0 <dump_file> [mode] [options]"
    echo ""
    echo -e "${GREEN}Modes:${NC}"
    echo "  full    - Import entire database (default)"
    echo "  user    - Import specific user (set USER=username)"
    echo "  table   - Import specific tables (set TABLES=table1,table2)"
    echo "  remap   - Import with user remapping (set FROMUSER=old TOUSER=new)"
    echo ""
    echo -e "${GREEN}Examples:${NC}"
    echo "  $0 data.dat"
    echo "  $0 data.dat full"
    echo "  USER=APP_USER $0 data.dat user"
    echo "  TABLES=EMP,DEPT $0 data.dat table"
    echo "  FROMUSER=PROD TOUSER=DEV $0 data.dat remap"
    echo ""
    echo -e "${GREEN}Steps:${NC}"
    echo "  1. Place your dump file in: ./tibero/dump/"
    echo "  2. Run this script with appropriate options"
    echo "  3. Check the logs for import status"
    echo ""
}

# Check if no arguments provided
if [ $# -lt 1 ]; then
    show_usage
    exit 1
fi

DUMP_FILE=$1
MODE=${2:-full}

# Check if container is running
if ! docker ps --format '{{.Names}}' | grep -q "^${CONTAINER}$"; then
    echo -e "${RED}Error: Tibero container '${CONTAINER}' is not running${NC}"
    echo "Please start the container first with: docker-compose -f tibero/docker-compose.tibero.yml up -d"
    exit 1
fi

# Check if dump file exists on host
if [ ! -f "./tibero/dump/${DUMP_FILE}" ]; then
    echo -e "${RED}Error: Dump file not found at ./tibero/dump/${DUMP_FILE}${NC}"
    echo ""
    echo "Available dump files:"
    ls -la ./tibero/dump/*.dat 2>/dev/null || echo "No .dat files found in ./tibero/dump/"
    exit 1
fi

echo -e "${GREEN}Starting Tibero data import...${NC}"
echo "Container: ${CONTAINER}"
echo "Dump file: ${DUMP_FILE}"
echo "Mode: ${MODE}"
echo ""

# Build the command based on mode
case ${MODE} in
    full)
        echo -e "${YELLOW}Performing full database import...${NC}"
        docker exec -it ${CONTAINER} /opt/tibero/scripts/import-data.sh ${DUMP_FILE} full
        ;;
    
    user)
        if [ -z "${USER}" ]; then
            echo -e "${RED}Error: USER environment variable not set${NC}"
            echo "Usage: USER=username $0 ${DUMP_FILE} user"
            exit 1
        fi
        echo -e "${YELLOW}Importing user: ${USER}${NC}"
        docker exec -it -e USER=${USER} ${CONTAINER} /opt/tibero/scripts/import-data.sh ${DUMP_FILE} user
        ;;
    
    table)
        if [ -z "${TABLES}" ]; then
            echo -e "${RED}Error: TABLES environment variable not set${NC}"
            echo "Usage: TABLES=table1,table2 $0 ${DUMP_FILE} table"
            exit 1
        fi
        echo -e "${YELLOW}Importing tables: ${TABLES}${NC}"
        docker exec -it -e TABLES=${TABLES} ${CONTAINER} /opt/tibero/scripts/import-data.sh ${DUMP_FILE} table
        ;;
    
    remap)
        if [ -z "${FROMUSER}" ] || [ -z "${TOUSER}" ]; then
            echo -e "${RED}Error: FROMUSER and TOUSER must be set${NC}"
            echo "Usage: FROMUSER=old TOUSER=new $0 ${DUMP_FILE} remap"
            exit 1
        fi
        echo -e "${YELLOW}Remapping from ${FROMUSER} to ${TOUSER}${NC}"
        docker exec -it -e FROMUSER=${FROMUSER} -e TOUSER=${TOUSER} ${CONTAINER} /opt/tibero/scripts/import-data.sh ${DUMP_FILE} remap
        ;;
    
    *)
        echo -e "${RED}Error: Unknown mode '${MODE}'${NC}"
        show_usage
        exit 1
        ;;
esac

# Show additional helpful commands
echo ""
echo -e "${CYAN}=== Helpful Commands ===${NC}"
echo "Check import logs:"
echo "  docker exec -it ${CONTAINER} ls -la /opt/tibero/instance/TIBERO/log/import_*.log"
echo ""
echo "View latest log:"
echo "  docker exec -it ${CONTAINER} tail -f /opt/tibero/instance/TIBERO/log/import_*.log"
echo ""
echo "Connect to Tibero:"
echo "  docker exec -it ${CONTAINER} tbsql tibero/tibero123!"