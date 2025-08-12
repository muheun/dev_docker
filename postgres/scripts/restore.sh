#!/bin/bash

# PostgreSQL 복원 스크립트
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE_DIR="$(dirname "$SCRIPT_DIR")"

# .env 파일 로드
if [ -f "$SERVICE_DIR/.env" ]; then
    set -a
    source "$SERVICE_DIR/.env"
    set +a
else
    echo "오류: .env 파일을 찾을 수 없습니다."
    exit 1
fi

# 백업 목록 표시
show_backups() {
    echo "사용 가능한 백업:"
    echo "=================="
    
    if [ -d "$SERVICE_DIR/dump" ]; then
        for dir in $(ls -1d "$SERVICE_DIR/dump"/*/ 2>/dev/null | sort -r); do
            if [ -f "$dir/backup_info.json" ] && [ -f "$dir/backup.sql.gz" ]; then
                dirname=$(basename "$dir")
                filesize=$(ls -lh "$dir/backup.sql.gz" | awk '{print $5}')
                echo "$dirname (크기: $filesize)"
            fi
        done
    fi
    echo ""
}

# 복원 실행
restore_backup() {
    local backup_path=$1
    
    if [ ! -f "$backup_path" ]; then
        echo "오류: 백업 파일을 찾을 수 없습니다: $backup_path"
        exit 1
    fi
    
    # 백업 정보 확인
    local backup_dir=$(dirname "$backup_path")
    local info_file="$backup_dir/backup_info.json"
    
    if [ -f "$info_file" ]; then
        echo "백업 정보:"
        cat "$info_file"
        echo ""
    fi
    
    # 확인
    echo "경고: 이 작업은 현재 데이터베이스를 덮어씁니다!"
    read -p "계속하시겠습니까? (y/N) " -n 1 -r
    echo
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "취소되었습니다."
        exit 0
    fi
    
    # 백업 파일을 컨테이너로 복사
    cp "$backup_path" "$SERVICE_DIR/data/restore.sql.gz"
    
    # 파일 크기 확인
    FILE_SIZE=$(stat -c%s "$backup_path" 2>/dev/null || stat -f%z "$backup_path" 2>/dev/null)
    FILE_SIZE_MB=$((FILE_SIZE / 1024 / 1024))
    
    echo "복원 시작..."
    echo "파일 크기: ${FILE_SIZE_MB}MB"
    
    # 복원 실행
    docker exec -i ${CONTAINER_NAME} bash -c "
        # 기존 연결 종료
        psql -U ${USER} -d postgres -c \"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '${DB}' AND pid <> pg_backend_pid();\"
        
        # 데이터베이스 재생성
        dropdb -U ${USER} ${DB} --if-exists
        createdb -U ${USER} ${DB}
        
        # 복원
        pv -s ${FILE_SIZE} < /var/lib/postgresql/data/restore.sql.gz | \
        gunzip | \
        psql -U ${USER} -d ${DB}
        
        # 임시 파일 삭제
        rm -f /var/lib/postgresql/data/restore.sql.gz
    "
    
    # 호스트의 임시 파일도 삭제
    rm -f "$SERVICE_DIR/data/restore.sql.gz"
    
    echo "복원이 완료되었습니다!"
}

# 메인 처리
if [ $# -eq 0 ]; then
    # 인자가 없으면 백업 목록 표시하고 선택 요청
    show_backups
    
    echo "복원할 백업을 선택하세요:"
    echo "1) 백업 디렉토리명 입력 (예: 20240731_143144_devdb)"
    echo "2) 전체 경로 입력"
    echo "3) 취소"
    echo ""
    read -p "선택: " choice
    
    case "$choice" in
        1)
            read -p "백업 디렉토리명: " backup_name
            backup_path="$SERVICE_DIR/dump/$backup_name/backup.sql.gz"
            restore_backup "$backup_path"
            ;;
        2)
            read -p "백업 파일 경로: " backup_path
            restore_backup "$backup_path"
            ;;
        *)
            echo "취소되었습니다."
            exit 0
            ;;
    esac
else
    # 인자가 있으면 직접 복원
    if [ -f "$1" ]; then
        restore_backup "$1"
    else
        # 디렉토리명으로 시도
        backup_path="$SERVICE_DIR/dump/$1/backup.sql.gz"
        restore_backup "$backup_path"
    fi
fi