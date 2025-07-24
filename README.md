# Development Docker Environment

개발용 데이터베이스 환경을 Docker Compose로 구성한 프로젝트입니다. 
모듈화된 구조로 필요한 서비스만 선택적으로 실행할 수 있습니다.

## 포함된 서비스

- **MariaDB 11** (포트: 3306)
- **PostgreSQL 16** (포트: 5432)
- **Redis 7** (포트: 6379)
- **Tibero 7.2.3** (포트: 8629, 8630)

## 프로젝트 구조

```
dev_docker/
├── docker-compose.yml          # 공통 네트워크 설정
├── .env                        # 환경 변수
├── mariadb/
│   ├── docker-compose.mariadb.yml
│   └── init/                   # MariaDB 초기화 스크립트
├── postgres/
│   ├── docker-compose.postgres.yml
│   └── init/                   # PostgreSQL 초기화 스크립트
├── redis/
│   └── docker-compose.redis.yml
├── tibero/
│   ├── docker-compose.tibero.yml
│   ├── Dockerfile
│   ├── init/                   # Tibero 초기화 스크립트
│   └── license/                # 라이센스 파일 디렉토리
├── data/                       # 데이터 볼륨
└── scripts/                    # 편의 스크립트
```

## 사전 준비사항

### 1. Docker 설치
- Docker Engine 및 Docker Compose가 설치되어 있어야 합니다.

### 2. Tibero 설정 (Tibero 사용 시)
- TmaxSoft에서 Tibero 7.2.3 설치 파일을 다운로드
- `tibero/tibero7.2.3.tar.gz` 파일로 저장
- 라이센스 파일을 `tibero/license/license.xml`에 저장

## 사용 방법

### 1. 환경 설정
`.env` 파일을 확인하고 필요시 패스워드를 변경하세요.

### 2. Tibero 초기화 (Tibero 사용 시)
Tibero는 컨테이너 시작 후 별도로 초기화가 필요합니다:

```bash
# Tibero 컨테이너 시작
./scripts/start-db.sh tibero

# Tibero 초기화 및 사용자 생성
./scripts/tibero/1.init.sh
```

### 3. 서비스 시작

#### 편의 스크립트 사용 (권장)

```bash
# 모든 서비스 시작
./scripts/start-all.sh

# 특정 서비스만 시작
./scripts/start-db.sh mariadb redis

# 모든 서비스 중지
./scripts/stop-all.sh
```

#### Docker Compose 직접 사용

```bash
# 모든 서비스 시작
docker-compose \
  -f docker-compose.yml \
  -f mariadb/docker-compose.mariadb.yml \
  -f postgres/docker-compose.postgres.yml \
  -f redis/docker-compose.redis.yml \
  -f tibero/docker-compose.tibero.yml \
  up -d

# MariaDB와 Redis만 시작
docker-compose \
  -f docker-compose.yml \
  -f mariadb/docker-compose.mariadb.yml \
  -f redis/docker-compose.redis.yml \
  up -d

# 개별 서비스 시작
docker-compose -f docker-compose.yml -f mariadb/docker-compose.mariadb.yml up -d
```

### 3. 서비스 상태 확인
```bash
# 실행 중인 컨테이너 확인
docker-compose ps

# 로그 확인
docker-compose logs -f [서비스명]
```

### 4. 서비스 중지
```bash
# 스크립트 사용
./scripts/stop-all.sh

# Docker Compose 직접 사용
docker-compose \
  -f docker-compose.yml \
  -f mariadb/docker-compose.mariadb.yml \
  -f postgres/docker-compose.postgres.yml \
  -f redis/docker-compose.redis.yml \
  -f tibero/docker-compose.tibero.yml \
  down

# 데이터 볼륨까지 삭제
docker-compose down -v
```

## 접속 정보

### MariaDB
- Host: localhost
- Port: 13306
- Root Password: root123!
- Database: devdb
- User: devuser
- Password: devpass123!

### PostgreSQL
- Host: localhost
- Port: 15432
- Database: devdb
- User: devuser
- Password: devpass123!

### Redis
- Host: localhost
- Port: 16379
- Password: redis123!

### Tibero
- Host: localhost
- Port: 18629
- SID: devdb
- User: devuser
- Password: dev123!

## 초기화 스크립트

각 데이터베이스의 초기화 스크립트는 다음 디렉토리에 추가할 수 있습니다:
- MariaDB: `mariadb/init/*.sql`
- PostgreSQL: `postgres/init/*.sql`
- Tibero: `tibero/init/*.sql`

컨테이너가 처음 실행될 때 해당 스크립트들이 자동으로 실행됩니다.

## 데이터 영속성

데이터는 `data/` 디렉토리에 저장됩니다:
- `data/mariadb/` - MariaDB 데이터
- `data/postgres/` - PostgreSQL 데이터
- `data/redis/` - Redis 데이터
- `data/tibero/` - Tibero 데이터

이 디렉토리들은 `.gitignore`에 포함되어 있어 Git에 커밋되지 않습니다.

## 문제 해결

### 포트 충돌
이미 사용 중인 포트가 있다면 각 서비스의 `docker-compose.*.yml` 파일에서 포트 매핑을 변경하세요:
```yaml
ports:
  - "13306:3306"  # 호스트 포트를 13306으로 변경
```

### Tibero 라이센스 오류
- 라이센스 파일이 `tibero/license/license.xml`에 있는지 확인
- 라이센스가 유효한지 확인

### 메모리 부족
Docker 설정에서 메모리 할당을 늘려주세요.

## 주의사항

1. 이 설정은 **개발 환경**용입니다. 프로덕션에서는 사용하지 마세요.
2. `.env` 파일은 민감한 정보를 포함하므로 절대 커밋하지 마세요.
3. Tibero는 상용 소프트웨어이므로 적절한 라이센스가 필요합니다.