# dev_docker — 개발용 빠른 DB Docker 설치 모음

이 프로젝트는 개발 목적으로 다양한 데이터베이스를 빠르게 실행·중지할 수 있도록 돕는 Docker 구성 모음입니다.
예: Oracle, MariaDB, Qdrant, Tibero 등

- 각 서비스는 독립 디렉터리로 제공됩니다.
- 개발 편의 위주의 기본 설정과 예시 스크립트를 포함합니다.

## 빠른 시작 (공통 규칙)

1) 서비스 디렉터리로 이동
2) `.env.example`을 `.env`로 복사한 뒤 필요한 값을 수정
3) `start.sh`로 컨테이너 실행, `stop.sh`로 중지/삭제

```bash
# 예시: Oracle 서비스 실행
cd oracle
cp .env.example .env
./scripts/start.sh        # 컨테이너 실행

# 중지/삭제
./scripts/stop.sh         # 중지만
./scripts/stop.sh --down  # 중지 + 컨테이너/네트워크 정리
```

## 공통 요구 사항
- Docker & Docker Compose 설치 필요
- 일부 서비스는 최초 실행 시 초기화 시간이 소요될 수 있습니다.

## 디렉터리별 안내
각 서비스 디렉터리 내 README.md에서 상세한 사용법(포트, 계정, 백업/복원, CLI 등)을 확인하세요.

## 주의 사항
- 이 저장소는 개발 환경용입니다. 운영 환경에서는 보안/성능 설정을 별도로 강화하세요.
- 데이터는 각 서비스의 데이터 디렉터리(또는 볼륨)에 유지됩니다. 중요한 데이터는 주기적으로 백업하세요.

## TIBERO 필요 파일
- **Installer** - tibero7.2.3.tar.gz
- **License** - license.xml (1개월마다 갱신 필요)