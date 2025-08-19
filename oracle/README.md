# Oracle Database 11g Docker 환경

Oracle Database 11g Express Edition (XE)를 Docker로 실행하는 개발 환경입니다.

## 주요 기능

- Oracle Database 11g XE (11.2.0.2)
- 한글 지원 (AL32UTF8 캐릭터셋)
- 개발 도구 포함 (vim, pv 등)
- 백업/복원 기능 (exp/imp)
- CLI 헬퍼 도구

## Oracle 11g XE 제한사항

- **최대 데이터 크기**: 11GB
- **최대 RAM 사용량**: 1GB
- **CPU**: 단일 인스턴스만 지원
- **라이선스**: 무료 개발/테스트용

## 시작하기

### 1. 네트워크 생성 (최초 1회)

```bash
docker network create dev-network
```

### 2. 서비스 시작

```bash
cd oracle
./scripts/start.sh
```

**주의**: 첫 실행 시 데이터베이스 초기화에 3-5분 정도 소요됩니다.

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

# 컨테이너 쉘 접속
./scripts/cli.sh shell

# Oracle 프로세스 확인
./scripts/cli.sh ps
```

### 데이터베이스 제어
```bash
# 데이터베이스 시작
./scripts/cli.sh start

# 데이터베이스 중지
./scripts/cli.sh stop

# 데이터베이스 재시작
./scripts/cli.sh restart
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

# 외부 백업 파일 복원
./scripts/restore.sh /path/to/backup.dmp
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

## 서비스 관리

### 서비스 시작
```bash
./scripts/start.sh
```

### 서비스 중지
```bash
./scripts/stop.sh         # 컨테이너 중지만
./scripts/stop.sh --down  # 컨테이너 삭제
```

## 환경 설정

### .env 파일 주요 설정
```bash
# Oracle 버전 (11g XE)
ORACLE_VERSION=11.2.0.2-xe
ORACLE_EDITION=xe

# 포트 설정
PORT=11521        # Oracle 리스너 포트
EM_PORT=15500     # Enterprise Manager 포트

# 성능 설정 (11g XE 제한)
PROCESSES=200
PGA_AGGREGATE_TARGET=200M
SGA_TARGET=512M

# 문자셋
ORACLE_CHARACTERSET=AL32UTF8
```

## 주의사항

1. **메모리 제한**: Oracle 11g XE는 최대 1GB RAM만 사용 가능합니다.
2. **데이터 크기**: 최대 11GB까지만 저장 가능합니다.
3. **초기화 시간**: 첫 실행 시 3-5분 정도 소요됩니다.
4. **데이터 영속성**: 데이터는 `./data` 디렉토리에 저장됩니다.
5. **백업 방식**: Oracle 11g는 exp/imp를 사용합니다 (Data Pump 대신).

## 문제 해결

### 컨테이너가 시작되지 않는 경우
```bash
# 로그 확인
docker logs dev-oracle1

# 메모리 부족 시 다른 컨테이너 중지
docker ps
docker stop [other_containers]
```

### 접속이 안 되는 경우
```bash
# 데이터베이스 준비 상태 확인
./scripts/cli.sh status

# 리스너 상태 확인
./scripts/cli.sh exec 'lsnrctl status'
```

### 한글 깨짐 문제
```bash
# NLS_LANG 환경변수 확인
./scripts/cli.sh env | grep NLS

# SQL*Plus에서 확인
SELECT * FROM NLS_DATABASE_PARAMETERS WHERE PARAMETER LIKE '%CHARACTERSET%';
```

### 백업/복원 오류
```bash
# Oracle 11g는 exp/imp 사용 (expdp/impdp 아님)
# 백업 로그 확인
cat ./dump/[백업디렉토리]/backup.log

# 복원 로그 확인
cat ./dump/[백업디렉토리]/restore_*.log
```

## Oracle 11g vs 21c 차이점

| 기능 | Oracle 11g XE | Oracle 21c XE |
|------|---------------|---------------|
| 최대 데이터 | 11GB | 12GB |
| 최대 RAM | 1GB | 2GB |
| CPU | 1개 | 2개 |
| PDB 지원 | ❌ | ✅ |
| Data Pump | exp/imp | expdp/impdp |
| 무료 라이선스 | ✅ | ✅ |

## 관련 링크

- [Oracle 11g XE 문서](https://docs.oracle.com/cd/E17781_01/index.htm)
- [Docker Hub - Oracle 11g XE](https://hub.docker.com/r/wnameless/oracle-xe-11g-r2)
- [Oracle JDBC 드라이버](https://www.oracle.com/database/technologies/appdev/jdbc-downloads.html)