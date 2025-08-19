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