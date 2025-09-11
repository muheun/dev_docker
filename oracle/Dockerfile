# Oracle 11g XE 이미지 사용
FROM wnameless/oracle-xe-11g-r2:latest

# 시간대 설정 (Asia/Seoul)
ENV TZ=Asia/Seoul
RUN ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo $TZ > /etc/timezone

# 개발 도구만 최소한으로 설치 + tzdata
RUN apt-get update && \
    apt-get install -y \
        vim \
        pv \
        net-tools \
        procps \
        tzdata \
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

# Named Volume을 사용하므로 빌드 시점 백업 불필요

# docker-entrypoint.sh 추가 (컨테이너 엔트리포인트)
COPY scripts/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# 컨테이너 엔트리포인트 스크립트를 사용하여 DB 시작 및 상태 로그 후 유지
CMD ["/bin/sh", "-c", "/usr/local/bin/docker-entrypoint.sh"]
