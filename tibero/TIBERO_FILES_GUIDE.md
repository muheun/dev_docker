# Tibero 파일 위치 가이드

## 디렉토리 구조

```
dev_docker/
└── tibero/
    ├── installer/          # Tibero 설치 파일
    │   └── tibero7.2.3.tar.gz
    ├── license/            # 라이센스 파일
    │   └── license.xml
    ├── dump/               # Import할 dump 파일
    │   ├── schema.sql      # 스키마 생성 스크립트
    │   └── data.dat        # 데이터 dump 파일
    ├── init/               # 자동 실행 초기화 스크립트
    │   └── 01_init.sql     # 추가 설정 스크립트
    └── scripts/            # 유틸리티 스크립트
        └── import-data.sh  # 데이터 import 도우미 스크립트
```

## 1. 설치 파일 위치
- 경로: `tibero/installer/tibero7.2.3.tar.gz`
- TmaxSoft에서 다운로드한 Tibero 설치 파일을 이 위치에 저장

## 2. 라이센스 파일 위치
- 경로: `tibero/license/license.xml`
- 발급받은 라이센스 파일을 이 위치에 저장
- 이미 docker-compose.tibero.yml에서 이 경로를 마운트하도록 설정됨

## 3. Dump 파일 위치
- 경로: `tibero/dump/`
- Import할 dump 파일들을 이 디렉토리에 저장
- 컨테이너 실행 후 수동으로 import 가능

## 4. 초기화 스크립트
- 경로: `tibero/init/`
- 컨테이너 시작 시 자동 실행될 SQL 스크립트
- 파일명을 숫자로 시작하면 순서대로 실행됨 (예: 01_init.sql, 02_users.sql)

## 사용 방법

### 1. 파일 준비
```bash
# 디렉토리 생성
mkdir -p tibero/installer tibero/dump

# 파일 복사 (예시)
cp ~/Downloads/tibero7.2.3.tar.gz tibero/installer/
cp ~/Downloads/license.xml tibero/license/
cp ~/backup/backup.dat tibero/dump/
```

### 2. Docker 이미지 빌드
```bash
docker-compose -f docker-compose.yml -f tibero/docker-compose.tibero.yml build
```

### 3. 컨테이너 시작
```bash
docker-compose -f docker-compose.yml -f tibero/docker-compose.tibero.yml up -d
```

### 4. Dump 파일 Import

#### 방법 1: tbImport 직접 사용
```bash
# 컨테이너 접속
docker exec -it dev-tibero bash

# 전체 데이터베이스 import
tbimport username=tibero password=tibero123! sid=TIBERO file=/opt/tibero/dump/backup.dat full=y

# 특정 사용자 데이터만 import
tbimport username=tibero password=tibero123! sid=TIBERO file=/opt/tibero/dump/backup.dat user=APP_USER

# 특정 테이블만 import
tbimport username=tibero password=tibero123! sid=TIBERO file=/opt/tibero/dump/backup.dat table=EMPLOYEES,DEPARTMENTS

# 사용자 변경하여 import (예: PROD_USER -> DEV_USER)
tbimport username=tibero password=tibero123! sid=TIBERO file=/opt/tibero/dump/backup.dat fromuser=PROD_USER touser=DEV_USER
```

#### 방법 2: Import 스크립트 사용 (권장)
```bash
# 컨테이너 외부에서 실행
docker exec dev-tibero /opt/tibero/scripts/import-data.sh backup.dat

# Full import
docker exec dev-tibero /opt/tibero/scripts/import-data.sh backup.dat full

# User mode import
docker exec -e USER=APP_USER dev-tibero /opt/tibero/scripts/import-data.sh backup.dat user

# Table mode import
docker exec -e TABLES=EMPLOYEES,DEPARTMENTS dev-tibero /opt/tibero/scripts/import-data.sh backup.dat table
```

#### Import 옵션 설명
- `full=y`: 전체 데이터베이스 import (SYS 제외)
- `user=username`: 특정 사용자의 객체만 import
- `table=table1,table2`: 특정 테이블만 import
- `fromuser/touser`: 소유자 변경하여 import
- `ignore=y`: 이미 존재하는 객체는 건너뛰고 계속 진행

## 주의사항
- 설치 파일과 라이센스 파일은 `.gitignore`에 포함되어 있어 Git에 커밋되지 않음
- 대용량 dump 파일도 Git에 포함하지 않도록 주의
- 라이센스 파일은 보안상 중요하므로 절대 공개 저장소에 커밋하지 않음

## Import 시 일반적인 문제 해결

### 1. 문자셋 관련 오류
```bash
# Import 시 문자셋 지정
tbimport username=tibero password=tibero123! sid=TIBERO file=backup.dat charset=UTF8
```

### 2. 권한 오류
```bash
# DBA 권한이 있는 사용자로 import
tbimport username=sys password=tibero sid=TIBERO file=backup.dat full=y as_sysdba=y
```

### 3. 테이블스페이스 오류
```bash
# 테이블스페이스 재매핑
tbimport username=tibero password=tibero123! sid=TIBERO file=backup.dat remap_tablespace=PROD_TBS:DEV_TBS
```

### 4. 대용량 파일 Import
- 로그 파일 위치 확인: `/opt/tibero/instance/TIBERO/log/`
- Import 진행 상황 모니터링
- 필요시 세션 수 증가