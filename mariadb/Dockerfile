FROM mariadb:11

# 개발 도구 설치
RUN apt-get update && \
    apt-get install -y \
        pv \
        vim \
        less \
        procps \
        net-tools \
        bc \
    && rm -rf /var/lib/apt/lists/*

# 컬러 및 alias 설정
RUN echo '# Custom aliases' >> /root/.bashrc && \
    echo 'alias ll="ls -la --color=auto"' >> /root/.bashrc && \
    echo 'alias l="ls -l --color=auto"' >> /root/.bashrc && \
    echo 'alias la="ls -A --color=auto"' >> /root/.bashrc && \
    echo 'alias grep="grep --color=auto"' >> /root/.bashrc && \
    echo 'alias diff="diff --color=auto"' >> /root/.bashrc && \
    echo '' >> /root/.bashrc && \
    echo '# Colored prompt' >> /root/.bashrc && \
    echo 'export PS1="\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]$ "' >> /root/.bashrc && \
    echo '' >> /root/.bashrc && \
    echo '# Enable color for ls' >> /root/.bashrc && \
    echo 'export LS_OPTIONS="--color=auto"' >> /root/.bashrc && \
    echo 'eval "$(dircolors)"' >> /root/.bashrc

# 기본 쉘을 bash로 설정
SHELL ["/bin/bash", "-c"]