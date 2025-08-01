FROM container-registry.oracle.com/database/express:21.3.0-xe

# 개발 도구 설치를 위한 yum 설정
USER root

# 개발 도구 설치
RUN yum update -y && \
    yum install -y \
        vim \
        less \
        procps \
        net-tools \
        bc \
        wget \
        unzip \
    && yum clean all

# pv 설치 (EPEL 저장소 필요)
RUN yum install -y epel-release && \
    yum install -y pv && \
    yum clean all

# 컬러 및 alias 설정
RUN echo '# Custom aliases' >> /home/oracle/.bashrc && \
    echo 'alias ll="ls -la --color=auto"' >> /home/oracle/.bashrc && \
    echo 'alias l="ls -l --color=auto"' >> /home/oracle/.bashrc && \
    echo 'alias la="ls -A --color=auto"' >> /home/oracle/.bashrc && \
    echo 'alias grep="grep --color=auto"' >> /home/oracle/.bashrc && \
    echo 'alias diff="diff --color=auto"' >> /home/oracle/.bashrc && \
    echo '' >> /home/oracle/.bashrc && \
    echo '# Colored prompt' >> /home/oracle/.bashrc && \
    echo 'export PS1="\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]$ "' >> /home/oracle/.bashrc && \
    echo '' >> /home/oracle/.bashrc && \
    echo '# Enable color for ls' >> /home/oracle/.bashrc && \
    echo 'export LS_OPTIONS="--color=auto"' >> /home/oracle/.bashrc && \
    echo '' >> /home/oracle/.bashrc && \
    echo '# Oracle environment' >> /home/oracle/.bashrc && \
    echo 'export ORACLE_HOME=/opt/oracle/product/21c/dbhomeXE' >> /home/oracle/.bashrc && \
    echo 'export ORACLE_SID=XE' >> /home/oracle/.bashrc && \
    echo 'export PATH=$ORACLE_HOME/bin:$PATH' >> /home/oracle/.bashrc && \
    echo 'export NLS_LANG=KOREAN_KOREA.AL32UTF8' >> /home/oracle/.bashrc

# Root 사용자에도 동일한 설정 추가
RUN cp /home/oracle/.bashrc /root/.bashrc

# Oracle 사용자로 전환
USER oracle

# 기본 쉘을 bash로 설정
SHELL ["/bin/bash", "-c"]