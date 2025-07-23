#!/bin/bash

echo "=================================================="
echo " Tibero Database Initialization"
echo "=================================================="
echo ""

# Check if container is running
if ! docker ps --format '{{.Names}}' | grep -q '^dev-tibero$'; then
    echo "ERROR: dev-tibero container is not running!"
    echo "Please start the container first:"
    echo "  ./scripts/start-db.sh tibero"
    exit 1
fi

# Load environment variables
if [ -f .env ]; then
    export $(cat .env | grep -v '^#' | xargs)
fi

echo "Initializing Tibero database..."
echo "  SID: ${TIBERO_SID}"
echo "  User: ${TIBERO_USER}"
echo ""

# Execute initialization in container
docker exec -it -u root \
    -e TIBERO_SID="${TIBERO_SID}" \
    -e TIBERO_USER="${TIBERO_USER}" \
    -e TIBERO_PASSWORD="${TIBERO_PASSWORD}" \
    dev-tibero bash -c '
    # Set up environment
    export TB_HOME="/opt/tibero"
    export TB_BASE="/opt/tibero"
    export TB_SID="${TIBERO_SID}"
    export TB_PROF_DIR="${TB_HOME}/bin/prof"
    export LD_LIBRARY_PATH="${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}"
    export PATH="${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}"
    export JAVA_HOME="/usr/lib/jvm/java-11-openjdk"
    
    # Fix permissions for mounted volumes
    echo "Fixing permissions..."
    chown -R tibero:dba "${TB_BASE}/database" "${TB_BASE}/dump" "${TB_BASE}/init" 2>/dev/null || true
    
    # Switch to tibero user for the rest
    su - tibero << TIBERO_INIT
    
    # Set up environment again for tibero user
    export TB_HOME="/opt/tibero"
    export TB_BASE="/opt/tibero"
    export TB_SID="${TIBERO_SID}"
    export TB_PROF_DIR="${TB_HOME}/bin/prof"
    export LD_LIBRARY_PATH="${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}"
    export PATH="${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}"
    export JAVA_HOME="/usr/lib/jvm/java-11-openjdk"
    
    # Check if database already initialized
    if [ -f "${TB_HOME}/config/${TB_SID}.tip" ]; then
        echo "Database already initialized."
        
        # Check if database is running
        if pgrep -f "tbsvr" > /dev/null; then
            echo "Tibero is already running."
        else
            echo "Starting Tibero..."
            ${TB_HOME}/bin/tbboot
        fi
    else
        echo ""
        echo "Creating new database..."
        
        # Create tip file
        echo "1. Creating tip file..."
        cd ${TB_HOME}/config && ./gen_tip.sh
        
        # Create database
        echo ""
        echo "2. Creating database (this may take a few minutes)..."
        cd ${TB_HOME}/bin && ./tb_create_db.sh
        
        echo ""
        echo "Database created successfully!"
        
        # Start the database
        echo ""
        echo "Starting Tibero database..."
        tbboot
    fi
    
    # Wait for database to be ready
    echo ""
    echo "Waiting for database to be ready..."
    for i in {1..30}; do
        if tbsql sys/tibero -c "SELECT 1 FROM DUAL" > /dev/null 2>&1; then
            echo "Database is ready!"
            break
        fi
        echo -n "."
        sleep 2
    done
    echo ""
    
    # Create user using PL/SQL block
    echo ""
    echo "Creating user '${TIBERO_USER}'..."
    
    tbsql sys/tibero << SQLEOF
SET SERVEROUTPUT ON
DECLARE
    v_count NUMBER;
    v_user VARCHAR2(30) := '${TIBERO_USER}';
    v_pass VARCHAR2(100) := '${TIBERO_PASSWORD}';
BEGIN
    SELECT COUNT(*) INTO v_count FROM DBA_USERS WHERE USERNAME = UPPER(v_user);
    IF v_count = 0 THEN
        EXECUTE IMMEDIATE 'CREATE USER ' || v_user || ' IDENTIFIED BY "' || v_pass || '"';
        EXECUTE IMMEDIATE 'GRANT CONNECT, RESOURCE, DBA TO ' || v_user;
        DBMS_OUTPUT.PUT_LINE('User ' || v_user || ' created successfully.');
    ELSE
        DBMS_OUTPUT.PUT_LINE('User ' || v_user || ' already exists.');
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('Error: ' || SQLERRM);
        RAISE;
END;
/
EXIT;
SQLEOF
    
    # Verify user creation
    echo ""
    echo "Verifying user creation..."
    if tbsql ${TIBERO_USER}/${TIBERO_PASSWORD} -c "SELECT USER FROM DUAL" 2>/dev/null | grep -qi ${TIBERO_USER}; then
        echo "User verification successful!"
        echo "User ${TIBERO_USER} can connect to the database."
    else
        echo "User verification failed!"
        echo "Attempting to check user in DBA_USERS..."
        tbsql sys/tibero -c "SELECT USERNAME FROM DBA_USERS WHERE USERNAME = UPPER('${TIBERO_USER}')" 2>&1
        exit 1
    fi
    
TIBERO_INIT
'

if [ $? -eq 0 ]; then
    echo ""
    echo "=================================================="
    echo " Tibero initialization completed successfully!"
    echo "=================================================="
    echo ""
    echo "Connection information:"
    echo "  Host: localhost"
    echo "  Port: 18629"
    echo "  SID: ${TIBERO_SID}"
    echo "  User: ${TIBERO_USER}"
    echo "  Password: ${TIBERO_PASSWORD}"
    echo ""
    echo "Test connection:"
    echo "  docker exec -it dev-tibero tbsql ${TIBERO_USER}/${TIBERO_PASSWORD}"
else
    echo ""
    echo "ERROR: Tibero initialization failed!"
    exit 1
fi