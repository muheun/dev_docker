# Docker 개발 환경

로컬 개발을 위한 데이터베이스 환경입니다.

## 포함된 서비스

| 서비스 | 버전 | 포트 | 기본 비밀번호 |
|--------|------|------|---------------|
| MariaDB | 11 | 13306 | root123! / dev123! |
| PostgreSQL | 16 | 15432 | dev123! |
| Redis | 7 | 16379 | dev123! |
| Tibero | 7.2.3 | 18629 | tibero / dev123! |

## 빠른 시작

```bash
# 모든 서비스 시작
./scripts/start.sh

# 특정 서비스만 시작
./scripts/start.sh mariadb redis

# 서비스 중지 (컨테이너 유지)
./scripts/stop.sh

# 서비스 중지 및 삭제
./scripts/stop.sh --down
```

## CLI 도구

각 데이터베이스에 대한 CLI 도구가 제공됩니다:

```bash
# MariaDB
./scripts/mariadb-cli.sh help

# PostgreSQL (기본 docker exec 사용)
docker exec -it dev-postgres1 psql -U devuser -d devdb

# Redis
./scripts/redis-cli.sh help

# Tibero
./scripts/tibero-cli.sh help
```

### 주요 CLI 명령어

```bash
# SQL 접속
./scripts/mariadb-cli.sh sql
./scripts/redis-cli.sh cli
./scripts/tibero-cli.sh sql

# 상태 확인
./scripts/mariadb-cli.sh status
./scripts/redis-cli.sh status
./scripts/tibero-cli.sh status

# 백업/복원 (MariaDB, Tibero만 지원)
./scripts/mariadb-cli.sh backup
./scripts/tibero-cli.sh backup
```

## Tibero 설정

Tibero는 상용 제품으로 추가 설정이 필요합니다:

1. TmaxSoft에서 Tibero 7.2.3 다운로드 → `tibero/tibero7.2.3.tar.gz`
2. 라이센스 파일 → `tibero/license/license.xml`
3. 초기화 실행:
   ```bash
   ./scripts/start.sh tibero
   ./scripts/tibero/1.init.sh
   ```

## 환경 설정

`.env` 파일에서 포트, 비밀번호 등을 변경할 수 있습니다.

## 데이터 저장

- 데이터는 `data/` 디렉토리에 저장됩니다
- 백업은 각 서비스의 `dump/` 디렉토리에 저장됩니다
- 이 디렉토리들은 Git에 포함되지 않습니다

## 주의사항

- 이 환경은 **개발 전용**입니다
- 프로덕션에서 사용하지 마세요
- 기본 비밀번호를 변경하여 사용하세요