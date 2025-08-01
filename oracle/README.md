# Oracle Database Docker 환경

Oracle Database Express Edition (XE) 21c를 Docker로 실행하는 개발 환경입니다.

## 주요 기능

- Oracle Database 21c Express Edition
- 한글 지원 (AL32UTF8 캐릭터셋)
- 개발 도구 포함 (vim, pv 등)
- 백업/복원 기능 (Data Pump)
- CLI 헬퍼 도구

## 시작하기

### 1. Oracle 이미지 다운로드

Oracle 공식 이미지를 사용하려면 먼저 Oracle Container Registry에 로그인해야 합니다:

```bash
docker login container-registry.oracle.com
# Oracle 계정으로 로그인
```

### 2. 서비스 시작

```bash
cd oracle
./scripts/start.sh
```

**주의**: 첫 실행 시 데이터베이스 초기화에 10-15분 정도 소요됩니다.

진행 상태 확인:
```bash
docker logs -f dev-oracle1
```

### 3. 개발 사용자 생성

데이터베이스가 준비되면:
```bash
./scripts/1.create-user.sh
```

## 접속 정보

### 기본 접속 정보
- **호스트**: localhost
- **포트**: 11521
- **SID**: XE
- **서비스명**: XE

### 계정 정보
- **SYS**: Sys123! (DBA 권한)
- **SYSTEM**: System123! (DBA 권한)
- **devuser**: dev123! (개발 사용자)

## CLI 사용법

### SQL*Plus 접속
```bash
# SYS로 접속
./scripts/cli.sh sql

# SYSTEM으로 접속
./scripts/cli.sh sql system

# 개발 사용자로 접속
./scripts/cli.sh sql devuser dev123!

# 상태 확인
./scripts/cli.sh status
```

### 백업/복원
```bash
# 백업 목록 보기
./scripts/backup.sh list

# 특정 스키마 백업
./scripts/backup.sh devuser

# 전체 데이터베이스 백업
./scripts/backup.sh full

# 복원
./scripts/restore.sh 20240101_120000_devuser
```

## 개발 도구 연결

### SQL Developer
- Connection Type: Basic
- Hostname: localhost
- Port: 11521
- Service name: XE

### DBeaver
- Server Host: localhost
- Port: 11521
- Database: XE
- Service name 사용 체크

### JDBC URL
```
jdbc:oracle:thin:@localhost:11521:XE
jdbc:oracle:thin:@localhost:11521/XE
```

## 주의사항

1. **라이선스**: Oracle Database Express Edition은 개발 및 테스트 용도로만 사용 가능합니다.
2. **메모리**: 최소 2GB RAM이 필요하며, docker-compose.yml에서 shm_size를 2gb로 설정했습니다.
3. **초기화 시간**: 첫 실행 시 10-15분 정도 소요됩니다.
4. **데이터 영속성**: 데이터는 `./data` 디렉토리에 저장됩니다.

## 문제 해결

### 컨테이너가 시작되지 않는 경우
```bash
# 로그 확인
docker logs dev-oracle1

# 메모리 부족 시 shm_size 증가
# docker-compose.yml에서 shm_size: 3gb로 변경
```

### 접속이 안 되는 경우
```bash
# 데이터베이스 준비 상태 확인
./scripts/cli.sh status

# 리스너 상태 확인
docker exec dev-oracle1 lsnrctl status
```

### 한글 깨짐 문제
```bash
# NLS_LANG 환경변수 확인
docker exec dev-oracle1 env | grep NLS_LANG

# SQL*Plus에서 확인
SELECT * FROM NLS_DATABASE_PARAMETERS WHERE PARAMETER LIKE '%CHARACTERSET%';
```