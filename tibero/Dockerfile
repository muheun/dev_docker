# Tibero 7.2.3 Docker Image
FROM rockylinux:8

# Arguments
ARG TIBERO_VERSION=7.2.3

# Environment variables
ENV TB_HOME=/opt/tibero \
    TB_BASE=/opt/tibero \
    PATH=$TB_HOME/bin:$TB_HOME/client/bin:$PATH \
    LD_LIBRARY_PATH=$TB_HOME/lib:$TB_HOME/client/lib:$LD_LIBRARY_PATH \
    JAVA_HOME=/usr/lib/jvm/java-11-openjdk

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
        hostname \
        java-11-openjdk \
        java-11-openjdk-devel \
        gdb \
        psmisc && \
    yum clean all

# Create tibero user and group
RUN groupadd -g 1000 dba && \
    useradd -u 1000 -g dba -m -s /bin/bash tibero

# Create directories
RUN mkdir -p ${TB_HOME} ${TB_BASE}/database ${TB_BASE}/init && \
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

# Copy license file
COPY --chown=tibero:dba license/license.xml ${TB_BASE}/license/

# Set up environment variables for tibero user
USER tibero
RUN echo 'export TB_HOME=/opt/tibero' >> ~/.bashrc && \
    echo 'export TB_BASE=/opt/tibero' >> ~/.bashrc && \
    echo 'export TB_SID=${TB_SID:-devdb}' >> ~/.bashrc && \
    echo 'export TB_PROF_DIR=${TB_HOME}/bin/prof' >> ~/.bashrc && \
    echo 'export LD_LIBRARY_PATH=${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}' >> ~/.bashrc && \
    echo 'export PATH=${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}' >> ~/.bashrc && \
    echo 'export JAVA_HOME=/usr/lib/jvm/java-11-openjdk' >> ~/.bashrc

# Create startup script
USER root
# Set up environment variables for root user as well
RUN echo 'export TB_HOME=/opt/tibero' >> /etc/profile.d/tibero.sh && \
    echo 'export TB_BASE=/opt/tibero' >> /etc/profile.d/tibero.sh && \
    echo 'export TB_SID=${TB_SID:-devdb}' >> /etc/profile.d/tibero.sh && \
    echo 'export TB_PROF_DIR=${TB_HOME}/bin/prof' >> /etc/profile.d/tibero.sh && \
    echo 'export LD_LIBRARY_PATH=${TB_HOME}/lib:${TB_HOME}/client/lib:${LD_LIBRARY_PATH}' >> /etc/profile.d/tibero.sh && \
    echo 'export PATH=${TB_HOME}/bin:${TB_HOME}/client/bin:${PATH}' >> /etc/profile.d/tibero.sh && \
    echo 'export JAVA_HOME=/usr/lib/jvm/java-11-openjdk' >> /etc/profile.d/tibero.sh && \
    chmod +x /etc/profile.d/tibero.sh

# Copy entrypoint script
COPY --chown=tibero:dba docker-entrypoint.sh /usr/local/bin/
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

USER tibero

# Expose Tibero ports
EXPOSE 8629 8630

# Set entrypoint and command
ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["tibero"]