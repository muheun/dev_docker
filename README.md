# Docker 개발 환경

Docker를 사용한 로컬 개발용 데이터베이스 환경입니다.

## 지원 서비스

- **MariaDB**: 관계형 데이터베이스
- **PostgreSQL**: 관계형 데이터베이스
- **Redis**: 인메모리 데이터 구조 저장소
- **Tibero**: 엔터프라이즈 관계형 데이터베이스 (라이센스 필요)

## 프로젝트 구조

각 서비스는 독립적으로 구성되어 있습니다:

```
service/
├── .env                    # 서비스별 환경변수
├── docker-compose.yml      # Docker Compose 설정
├── Dockerfile              # Docker 이미지 정의
├── scripts/               # 관리 스크립트
│   ├── start.sh          # 서비스 시작
│   ├── stop.sh           # 서비스 중지
│   ├── cli.sh            # CLI 도구
│   ├── backup.sh         # 백업
│   ├── restore.sh        # 복원
│   └── create-user.sh    # 사용자 생성
├── data/                 # 데이터 파일 (gitignore)
├── dump/                 # 백업 파일
└── init/                 # 초기화 스크립트
```

## 빠른 시작

### 1. 개별 서비스 시작

```bash
# MariaDB 시작
cd mariadb
./scripts/start.sh

# PostgreSQL 시작
cd postgres
./scripts/start.sh

# Redis 시작
cd redis
./scripts/start.sh

# Tibero 시작 (라이센스 필요)
cd tibero
./scripts/start.sh
./scripts/1.init.sh        # 첫 실행 시 초기화 필요
./scripts/2.1.create-user.sh # 사용자 생성
```

### 2. CLI 사용

```bash
# MariaDB SQL 접속
cd mariadb
./scripts/cli.sh sql

# PostgreSQL SQL 접속
cd postgres
./scripts/cli.sh sql

# Redis CLI 접속
cd redis
./scripts/cli.sh cli

# Tibero SQL 접속
cd tibero
./scripts/cli.sh sql
```

## 서비스별 정보

### MariaDB
- 포트: 13306
- 기본 데이터베이스: devdb
- 기본 사용자: devuser / dev123!
- Root 비밀번호: root123!

### PostgreSQL
- 포트: 15432
- 기본 데이터베이스: devdb
- 기본 사용자: devuser / dev123!

### Redis
- 포트: 16379
- 비밀번호: dev123!

### Tibero
- 포트: 18629 (리스너: 18630)
- SID: devdb
- 기본 사용자: devuser / dev123!
- **주의**: 라이센스 파일 필요 (tibero/license/license.xml)

## 백업 및 복원

각 서비스는 자체 백업/복원 기능을 제공합니다:

```bash
# 백업
cd mariadb
./scripts/backup.sh

# 복원
./scripts/restore.sh
```

## 새 인스턴스 추가

서비스 폴더를 복사하고 .env 파일만 수정하면 됩니다:

```bash
# MariaDB 두 번째 인스턴스 생성
cp -r mariadb mariadb2
cd mariadb2

# .env 편집 (포트와 컨테이너 이름 변경)
vim .env
# PORT=13307
# CONTAINER_NAME=dev-mariadb2

# 시작
./scripts/start.sh
```

## 주의사항

1. 이것은 개발 환경용입니다. 프로덕션에서 사용하지 마세요.
2. 기본 비밀번호가 설정되어 있습니다. 필요시 변경하세요.
3. data/ 폴더는 git에서 무시됩니다.
4. Tibero는 상용 라이센스가 필요합니다.