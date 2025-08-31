FROM qdrant/qdrant:latest

# 개발 도구 설치
USER root

RUN apt-get update && apt-get install -y \
    curl \
    jq \
    vim \
    pv \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# 작업 디렉토리 설정
WORKDIR /qdrant

# 포트 노출
EXPOSE 6333 6334

# 기본 실행 명령
ENTRYPOINT ["./qdrant"]