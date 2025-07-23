# Tibero 7.2.3 Docker Image
FROM rockylinux:8

# Arguments
ARG TIBERO_VERSION=7.2.3

# Environment variables
ENV TB_HOME=/opt/tibero \
    TB_BASE=/opt/tibero \
    PATH=$TB_HOME/bin:$TB_HOME/client/bin:$PATH \
    LD_LIBRARY_PATH=$TB_HOME/lib:$TB_HOME/client/lib:$LD_LIBRARY_PATH

# Install required packages
RUN yum update -y && \
    yum install -y \
        glibc \
        libaio \
        gcc \
        gcc-c++ \
        libgcc \
        libstdc++ \
        libaio-devel \
        ncurses \
        ncurses-devel \
        ncurses-libs \
        make \
        file \
        net-tools \
        which \
        wget \
        tar \
        gzip \
        unzip \
        procps \
        hostname && \
    yum clean all

# Create tibero user and group
RUN groupadd -g 1000 dba && \
    useradd -u 1000 -g dba -m -s /bin/bash tibero

# Create directories
RUN mkdir -p ${TB_HOME} ${TB_BASE}/database ${TB_BASE}/license ${TB_BASE}/init && \
    chown -R tibero:dba ${TB_HOME} ${TB_BASE}

# Switch to tibero user
USER tibero
WORKDIR ${TB_HOME}

# Copy Tibero installation files
# Note: Place the Tibero installation file in tibero/installer/tibero7.2.3.tar.gz
COPY --chown=tibero:dba installer/tibero7.2.3.tar.gz /tmp/

# Extract and install Tibero
RUN cd /tmp && \
    tar -xzf tibero7.2.3.tar.gz && \
    mv tibero7/* ${TB_HOME}/ && \
    rm -rf tibero7 tibero7.2.3.tar.gz && \
    chown -R tibero:dba ${TB_HOME}

# Create dump directory for import files
RUN mkdir -p ${TB_BASE}/dump && \
    chown tibero:dba ${TB_BASE}/dump

# Create startup script
USER root
RUN echo '#!/bin/bash' > /usr/local/bin/docker-entrypoint.sh && \
    echo 'set -e' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '# Set up Tibero environment globally' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'export TB_HOME=/opt/tibero' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'export TB_SID=${TB_SID:-TIBERO}' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'export TB_PROF_DIR=${TB_HOME}/bin/prof' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'export LD_LIBRARY_PATH=${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'export PATH=${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '# Check if license exists' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'if [ ! -f "${TB_HOME}/license/license.xml" ]; then' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    echo "ERROR: License file not found at ${TB_HOME}/license/license.xml"' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    echo "Please place your Tibero license file in ./tibero/license/license.xml"' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    exit 1' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'fi' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '# Initialize database if not exists' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'if [ ! -d "${TB_BASE}/database/${TB_SID}" ]; then' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    echo "Initializing Tibero database..."' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    # Create tip file' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    cd ${TB_HOME}/config && ./gen_tip.sh' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    # Create database' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    cd ${TB_HOME}/bin && ./tb_create_db.sh' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    # Start database' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    ${TB_HOME}/bin/tbboot' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    # Configure database settings' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    ${TB_HOME}/bin/tbsql -s sys/tibero <<EOF' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'ALTER SYSTEM SET MAX_SESSION_COUNT=200;' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'ALTER SYSTEM SET LISTENER_PORT=8629;' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'CREATE USER ${TIBERO_USER} IDENTIFIED BY ${TIBERO_PASSWORD};' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'GRANT CONNECT, RESOURCE, DBA TO ${TIBERO_USER};' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'EXIT;' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'EOF' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    # Run init scripts' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    for f in ${TB_BASE}/init/*.sql; do' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '        if [ -f "$f" ]; then' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '            echo "Running $f"' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '            ${TB_HOME}/bin/tbsql -s ${TIBERO_USER}/${TIBERO_PASSWORD} @"$f"' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '        fi' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    done' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'else' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    echo "Starting existing Tibero database..."' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '    ${TB_HOME}/bin/tbboot' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'fi' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '' >> /usr/local/bin/docker-entrypoint.sh && \
    echo '# Keep container running' >> /usr/local/bin/docker-entrypoint.sh && \
    echo 'tail -f ${TB_HOME}/instance/${TB_SID}/log/slog/sys.log' >> /usr/local/bin/docker-entrypoint.sh && \
    chmod +x /usr/local/bin/docker-entrypoint.sh

USER tibero

# Expose Tibero ports
EXPOSE 8629 8630

# Set entrypoint
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]