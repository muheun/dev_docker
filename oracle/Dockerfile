# Oracle 11g XE 이미지 사용
FROM wnameless/oracle-xe-11g-r2:latest

# 개발 도구만 최소한으로 설치
RUN apt-get update && \
    apt-get install -y \
        vim \
        pv \
        net-tools \
        procps \
    && rm -rf /var/lib/apt/lists/*

# Oracle 환경변수를 시스템 전체에 영구 설정
RUN echo '#!/bin/bash' > /etc/profile.d/oracle.sh && \
    echo 'export ORACLE_HOME=/u01/app/oracle/product/11.2.0/xe' >> /etc/profile.d/oracle.sh && \
    echo 'export ORACLE_SID=XE' >> /etc/profile.d/oracle.sh && \
    echo 'export PATH=$ORACLE_HOME/bin:$PATH' >> /etc/profile.d/oracle.sh && \
    echo 'export LD_LIBRARY_PATH=$ORACLE_HOME/lib:$LD_LIBRARY_PATH' >> /etc/profile.d/oracle.sh && \
    echo 'export NLS_LANG=AMERICAN_AMERICA.AL32UTF8' >> /etc/profile.d/oracle.sh && \
    chmod +x /etc/profile.d/oracle.sh

# oracle 사용자의 .bashrc에도 설정 추가 (su - oracle 시 자동 로드)
RUN if [ -d /home/oracle ]; then \
        echo '' >> /home/oracle/.bashrc && \
        echo '# Oracle 환경변수' >> /home/oracle/.bashrc && \
        echo 'export ORACLE_HOME=/u01/app/oracle/product/11.2.0/xe' >> /home/oracle/.bashrc && \
        echo 'export ORACLE_SID=XE' >> /home/oracle/.bashrc && \
        echo 'export PATH=$ORACLE_HOME/bin:$PATH' >> /home/oracle/.bashrc && \
        echo 'export LD_LIBRARY_PATH=$ORACLE_HOME/lib:$LD_LIBRARY_PATH' >> /home/oracle/.bashrc && \
        echo 'export NLS_LANG=AMERICAN_AMERICA.AL32UTF8' >> /home/oracle/.bashrc; \
    else \
        echo "Oracle home directory not found, skipping .bashrc setup"; \
    fi

# root 사용자도 Oracle 명령어 사용 가능하도록 설정
RUN echo '' >> /root/.bashrc && \
    echo '# Oracle 환경변수' >> /root/.bashrc && \
    echo 'source /etc/profile.d/oracle.sh' >> /root/.bashrc

# Oracle 데이터 사전 초기화 (빌드 시점에 데이터 생성)
RUN /usr/sbin/startup.sh && \
    sleep 60 && \
    mkdir -p /u01/app/oracle/oradata_backup && \
    cp -R /u01/app/oracle/oradata/* /u01/app/oracle/oradata_backup/ && \
    su - oracle -c "sqlplus / as sysdba <<< 'shutdown immediate;'" || true

# startup-wrapper.sh 추가 (데이터 디렉토리 권한 자동 수정)
COPY scripts/startup-wrapper.sh /usr/local/bin/startup-wrapper.sh
RUN chmod +x /usr/local/bin/startup-wrapper.sh

# CMD 변경하여 wrapper 스크립트 사용
CMD ["/bin/sh", "-c", "/usr/local/bin/startup-wrapper.sh"]