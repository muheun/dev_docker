# Tibero 데이터베이스 개발 환경

## 개요
Tibero 7.2.3 데이터베이스를 Docker 컨테이너로 구성한 개발 환경입니다.

## 주요 기능
- 자동화된 초기화 프로세스
- 사용자 정의 사용자 생성
- 데이터 임포트/익스포트 지원
- 편리한 CLI 도구 제공
- 헬스체크를 통한 상태 모니터링

## 빠른 시작

### 1. 컨테이너 시작
```bash
# Tibero 컨테이너 시작
./scripts/start.sh tibero
```

### 2. 데이터베이스 초기화
```bash
# 데이터베이스 초기화 (최초 1회)
./scripts/tibero/1.init.sh
```

### 3. 사용자 생성
```bash
# 기본 사용자 생성 (devuser/dev123!)
./scripts/tibero/2.1.create-user.sh

# 사용자 정의 계정 생성
./scripts/tibero/2.1.create-user.sh myuser mypassword
```

## CLI 도구 사용법

tibero-cli.sh 스크립트를 통해 컨테이너 내부 명령어를 쉽게 실행할 수 있습니다:

```bash
# SQL 접속 (sys 계정)
./scripts/tibero-cli.sh sql

# 특정 사용자로 SQL 접속
./scripts/tibero-cli.sh sql devuser/dev123!

# 컨테이너 쉘 접속
./scripts/tibero-cli.sh shell

# 데이터베이스 상태 확인
./scripts/tibero-cli.sh status

# 데이터베이스 재시작
./scripts/tibero-cli.sh restart

# 실시간 로그 보기
./scripts/tibero-cli.sh logs -f
```

## 접속 정보
- **호스트**: localhost
- **포트**: 18629
- **기본 SID**: devdb
- **시스템 계정**: sys/tibero

### 외부 접속
```bash
# tbsql 클라이언트를 통한 접속
tbsql devuser/dev123!@localhost:18629

# JDBC URL
jdbc:tibero:thin:@localhost:18629:devdb
```

## 데이터 관리

### 데이터 임포트
```bash
# dump 파일을 tibero/dump 디렉토리에 복사 후
docker exec -it dev-tibero /opt/tibero/init/import-data.sh backup.dat

# 특정 사용자 데이터만 임포트
USER=APP_USER docker exec -it dev-tibero /opt/tibero/init/import-data.sh backup.dat user

# 테이블 단위 임포트
TABLES=EMP,DEPT docker exec -it dev-tibero /opt/tibero/init/import-data.sh backup.dat table
```

### 데이터 익스포트
```bash
# 전체 데이터베이스 익스포트
docker exec -it dev-tibero bash -c "tbexport username=sys password=tibero file=/opt/tibero/dump/full_backup.dat full=y"

# 특정 사용자 데이터 익스포트
docker exec -it dev-tibero bash -c "tbexport username=sys password=tibero file=/opt/tibero/dump/user_backup.dat user=devuser"
```

## 디렉토리 구조
```
tibero/
├── Dockerfile              # Tibero 이미지 정의
├── docker-compose.tibero.yml  # Docker Compose 설정
├── docker-entrypoint.sh    # 컨테이너 시작 스크립트
├── init/                   # 초기화 관련 스크립트
│   ├── create_user.sql     # 사용자 생성 SQL (참고용)
│   └── import-data.sh      # 데이터 임포트 헬퍼
├── dump/                   # 덤프 파일 디렉토리
└── README.md              # 이 문서
```

## 환경 변수
`.env` 파일에서 다음 환경 변수를 설정할 수 있습니다:
- `TIBERO_SID`: 데이터베이스 SID (기본: devdb)
- `TIBERO_USER`: 기본 사용자명 (기본: devuser)
- `TIBERO_PASSWORD`: 기본 비밀번호 (기본: dev123!)

## 문제 해결

### 컨테이너가 시작되지 않는 경우
```bash
# 컨테이너 로그 확인
docker logs dev-tibero

# 컨테이너 상태 확인
docker ps -a | grep dev-tibero
```

### 데이터베이스 연결 실패
```bash
# 데이터베이스 프로세스 확인
./scripts/tibero-cli.sh ps

# 데이터베이스 상태 확인
./scripts/tibero-cli.sh status

# 수동으로 데이터베이스 시작
./scripts/tibero-cli.sh start
```

### 초기화 오류 발생 시
```bash
# 컨테이너 삭제 및 재생성
docker-compose -f tibero/docker-compose.tibero.yml down -v
docker-compose -f tibero/docker-compose.tibero.yml up -d

# 초기화 재시도
./scripts/tibero/1.init.sh
```

### 메모리 부족 오류
Docker Desktop의 메모리 할당을 최소 4GB 이상으로 설정하세요.

## 주의사항
- 이 구성은 개발 환경용입니다. 프로덕션 환경에서는 보안 설정을 강화해야 합니다.
- 컨테이너 재시작 시 데이터는 유지되지만, 백업을 권장합니다.
- Windows 환경에서는 파일 권한 문제가 발생할 수 있습니다.